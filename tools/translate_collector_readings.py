#!/usr/bin/env python3
"""Translate selected Collector reading lessons and checkpoint each response."""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from itertools import groupby
from getpass import getuser
from html import unescape
import json
from pathlib import Path
import re
import subprocess
import sys
from time import monotonic, sleep
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

from check_collector_handoff import check_location, check_source, identity, load_originals
from prepare_collector_lessons import is_japanese, json_digest, load_deepl_translations, planned_lessons
from receive_collector import MIB, documents, read_json, require, write_json

KEYCHAIN_PROVIDERS = {"deepl": "DeepL", "google": "Google Translation", "azure": "Azure Translator"}


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, url):
        return None


def read_key(provider):
    result = subprocess.run(
        ["/usr/bin/security", "find-generic-password", "-a", getuser(),
         "-s", f"Eigonou {KEYCHAIN_PROVIDERS[provider]} API", "-w"],
        capture_output=True, text=True, check=False,
    )
    key = result.stdout.strip()
    require(result.returncode == 0 and re.fullmatch(r"[A-Za-z0-9_-]+(?::[A-Za-z0-9]+)?", key),
            f"The {KEYCHAIN_PROVIDERS[provider]} key could not be read from the macOS Keychain")
    return key


def request_json(url, headers, payload=None):
    opener = build_opener(ProxyHandler({}), NoRedirect())
    request = Request(url,
                      data=json.dumps(payload).encode() if payload is not None else None,
                      headers={**headers, "Content-Type": "application/json"})
    with opener.open(request, timeout=30) as response:
        return json.loads(response.read(MIB))


def deepl_request(api_key, endpoint, payload=None):
    host = "api-free.deepl.com" if api_key.endswith(":fx") else "api.deepl.com"
    return request_json(f"https://{host}/v2/{endpoint}", {"Authorization": f"DeepL-Auth-Key {api_key}"}, payload)


def translated_texts(provider, api_key, texts, azure_region):
    if provider == "deepl":
        return deepl_request(api_key, "translate", {"text": texts, "source_lang": "EN",
                             "target_lang": "JA", "context": "\n".join(texts),
                             "show_billed_characters": True})["translations"]
    if provider == "google":
        response = request_json("https://translation.googleapis.com/language/translate/v2",
                                {"X-Goog-Api-Key": api_key},
                                {"q": texts, "source": "en", "target": "ja", "format": "text"})
        return [{"text": unescape(row["translatedText"])} for row in response["data"]["translations"]]
    headers = {"Ocp-Apim-Subscription-Key": api_key}
    if azure_region:
        headers["Ocp-Apim-Subscription-Region"] = azure_region
    query = urlencode({"api-version": "3.0", "from": "en", "to": "ja", "textType": "plain"})
    response = request_json(f"https://api.cognitive.microsofttranslator.com/translate?{query}",
                            headers, [{"text": text} for text in texts])
    return [{"text": row["translations"][0]["text"]} for row in response]


def provider_limited(provider, error):
    if error.code == 429 or (provider == "deepl" and error.code == 456):
        return True
    if provider != "google" or error.code != 403:
        return False
    try:
        detail = json.loads(error.read(MIB)).get("error", {})
    except (ValueError, AttributeError):
        return False
    return any(row.get("reason") in {"rateLimitExceeded", "userRateLimitExceeded", "dailyLimitExceeded",
                                   "quotaExceeded"} for row in detail.get("errors", []))


def translate(api_key, lessons, provider="deepl", azure_region=None):
    passages = [[row["english"] for row in lesson["sentences"]] for lesson in lessons]
    texts = [text for lesson, passage in zip(lessons, passages) for text in (*passage, lesson["title"])]
    started = monotonic()
    for retry_delay in (5, 15, None):
        try:
            result = translated_texts(provider, api_key, texts, azure_region)
        except HTTPError as error:
            if error.code != 429 or retry_delay is None:
                raise
            retry_after = error.headers.get("Retry-After", "")
            sleep(max(retry_delay, min(30, int(retry_after))) if retry_after.isdecimal() else retry_delay)
        else:
            break
    require(len(result) == len(texts), f"{provider} returned an unexpected number of translations")
    require(all(isinstance(row.get("text"), str) for row in result),
            f"{provider} returned a malformed translation response")
    seconds = round((monotonic() - started) / len(lessons), 3)
    offset = 0
    records = []
    for lesson in lessons:
        units = lesson["sentences"]
        end = offset + len(units)
        heading = result[end]
        translated = result[offset:end]
        offset = end + 1
        missing_units = [unit["id"] for unit, row in zip(units, translated) if not is_japanese(row["text"])]
        missing_heading = not heading["text"].strip()
        if missing_units or missing_heading:
            records.append({"hold": {"provider": provider, "missing_japanese_unit_ids": missing_units,
                                     "missing_heading": missing_heading}})
            continue
        records.append({
            "seconds": seconds,
            "provider": provider,
            "translated_section": heading["text"].strip(),
            "heading_billed_characters": heading.get("billed_characters"),
            "units": [{"id": unit["id"], "english": unit["english"], "translation": row["text"],
                       "billed_characters": row.get("billed_characters")} for unit, row in zip(units, translated)],
        })
    return records


def run(args):
    payload = args.pack / "articles.jsonl"
    receipt = read_json(args.pack / "receipt.json")
    manifest = read_json(args.pack / "manifest.json")
    plan = read_json(args.plan, 128 * MIB)
    require(receipt.get("outcome") == "structurally_verified"
            and plan.get("status") == "candidates_only"
            and plan.get("archive_sha256") == receipt.get("archive_sha256")
            and json_digest(payload) == manifest.get("articles_sha256"), "plan and verified article pack differ")
    planned = planned_lessons([row for _, row in documents(payload)], plan)
    keys = {f"{key[0]}:{key[1]}": key for key in planned}
    selectors = read_json(args.selection)["lessons"]
    require(isinstance(selectors, list) and selectors and len(set(selectors)) == len(selectors)
            and set(selectors) <= keys.keys(), "selection includes duplicate or unverified lessons")
    articles = [planned[keys[label]][0] for label in selectors]
    originals = load_originals(args.raw, articles)
    for label in selectors:
        article, lesson = planned[keys[label]]
        source = article["source"]
        original = originals[identity(source)]
        check_source(source, original)
        for unit in lesson["sentences"]:
            check_location(unit, original)
    saved = {"lessons": {}, "held": {}}
    if args.output.exists():
        saved = read_json(args.output, 128 * MIB)
        saved.setdefault("held", {})
        require(isinstance(saved["lessons"], dict) and isinstance(saved["held"], dict),
                "invalid translation checkpoint")
        require(saved["lessons"] or saved["held"], "empty translation checkpoint")
        if saved["lessons"]:
            load_deepl_translations(args.output, planned)
    processed = saved["lessons"].keys() | saved["held"].keys()
    require(processed <= set(selectors) and not saved["lessons"].keys() & saved["held"].keys(),
            "translation checkpoint overlaps or contains lessons outside the selection")
    remaining = [label for label in selectors if label not in processed]
    characters = sum(len(planned[keys[label]][1]["title"])
                     + sum(len(unit["english"]) for unit in planned[keys[label]][1]["sentences"])
                     for label in remaining)
    print(f"{len(remaining)} lessons / {characters} characters need translation; "
          f"{len(saved['lessons'])} already saved, {len(saved['held'])} held", flush=True)
    if args.dry_run or not remaining:
        return
    provider = args.provider
    keys_by_provider = {name: read_key(name) for name in (provider, args.fallback) if name}
    if args.check_budget and provider == "deepl":
        usage = deepl_request(keys_by_provider["deepl"], "usage")
        available = usage["character_limit"] - usage["character_count"]
        print(f"Remaining DeepL allowance before this batch: {available} characters", flush=True)
        if characters > available:
            require(args.fallback, f"DeepL has {available} characters remaining; this batch needs {characters}")
            provider = args.fallback
            print(f"Using {provider} because the DeepL allowance is too small", flush=True)

    def translate_group(labels, active):
        inputs = [planned[keys[label]] for label in labels]
        records = translate(keys_by_provider[active], [lesson for _, lesson in inputs], active, args.azure_region)
        for record, (article, lesson) in zip(records, inputs):
            if "hold" not in record:
                record.update(source=article["source"], section=lesson["title"], request_group=labels[0])
        return dict(zip(labels, records))

    def checkpoint(records):
        previous = len(saved["lessons"]) + len(saved["held"])
        for label, record in records.items():
            if "hold" in record:
                saved["held"][label] = record["hold"]
            else:
                saved["lessons"][label] = record
        write_json(args.output, saved)
        current = len(saved["lessons"]) + len(saved["held"])
        if previous // 10 < current // 10 or current == len(selectors):
            print(f"{current}/{len(selectors)} processed: {len(saved['lessons'])} translated, "
                  f"{len(saved['held'])} held", flush=True)

    started = monotonic()
    groups = []
    for _, consecutive in groupby(remaining, key=lambda label: keys[label][0]):
        labels = list(consecutive)
        groups.extend(labels[i:i + args.batch_lessons] for i in range(0, len(labels), args.batch_lessons))
    # Keep only one wave in flight so a failed request stops further API spending.
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        for offset in range(0, len(groups), args.workers):
            wave = {pool.submit(translate_group, labels, provider): labels
                    for labels in groups[offset:offset + args.workers]}
            failures = []
            for job in as_completed(wave):
                try:
                    records = job.result()
                except (OSError, ValueError, KeyError, TypeError) as failure:
                    failures.append((wave[job], failure))
                    continue
                checkpoint(records)
            if failures:
                if provider == args.fallback or not args.fallback or not all(
                    isinstance(error, HTTPError) and provider_limited(provider, error) for _, error in failures
                ):
                    raise failures[0][1]
                provider = args.fallback
                print(f"Provider limit reached; using {provider} for the remaining lessons", flush=True)
                for labels, _ in failures:
                    checkpoint(translate_group(labels, provider))
    saved["last_run_wall_seconds"] = round(monotonic() - started, 3)
    write_json(args.output, saved)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("pack", "raw", "plan", "selection", "output"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--workers", type=int, choices=range(1, 7), default=1)
    parser.add_argument("--batch-lessons", type=int, choices=range(1, 9), default=1)
    parser.add_argument("--provider", choices=KEYCHAIN_PROVIDERS, default="deepl")
    parser.add_argument("--fallback", choices=KEYCHAIN_PROVIDERS)
    parser.add_argument("--azure-region")
    parser.add_argument("--check-budget", action="store_true", help="check the remaining DeepL allowance before sending")
    args = parser.parse_args()
    if args.fallback == args.provider:
        parser.error("--fallback must be different from --provider")
    try:
        run(args)
    except HTTPError as error:
        sys.exit(f"Translation API returned HTTP {error.code}")
    except URLError:
        sys.exit("Could not connect to the translation API")
    except (OSError, ValueError, KeyError, TypeError) as error:
        sys.exit(str(error))
