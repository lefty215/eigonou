"""ブックの表紙（写真のないシリーズとおすすめの棚）を作る。

絵柄は Google の Material Icons（Apache License 2.0）を、Android Studio に同梱のファイルから読む。
下の表に「シリーズID: 大きい絵, 背景の絵」を書き、色はジャンルごとの色を少しずつずらして決める。

使い方: python3 tools/build_covers.py            （macOS のみ。swift を使って描く）
        python3 tools/build_covers.py ID [ID...]  （指定したシリーズの表紙だけを描く）
"""
import colorsys, json, re, subprocess, sys, tempfile, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
JAR = "/Applications/Android Studio.app/Contents/plugins/android/lib/android.jar"
ASSETS = ROOT / "Eigonou/Assets.xcassets"

MOTIFS = {
    "computer-science-reading": "style sort",
    "culture-series-reading": "rocket_launch public",
    "popular-culture-reading": "headphones graphic_eq",
    "representation-learning-reading": "hub scatter_plot",
    "collector-batch-food": "restaurant_menu mosque",
    "collector-batch-agriculture": "agriculture grass",
    "collector-batch-art": "palette brush",
    "collector-batch-technology": "handyman settings",
    "book-lost-film": "camera_roll question_mark",
    "book-first-farmers": "grass wb_sunny",
    "book-japan-detours": "tram train",
    "book-popsicle": "icecream ac_unit",
    "book-computer-jokes": "smart_toy sentiment_very_satisfied",
    "book-mars-and-earth": "public layers",
    "book-airport-codes": "airplane_ticket flight",
    "book-wild-asia": "pets forest",
    "book-wedding-abroad": "favorite church",
    "book-farewell-journey": "local_florist luggage",
    "book-lombok-harbour": "directions_boat waves",
    "book-sweden-overland": "directions_railway ac_unit",
    "book-europe-by-bus": "directions_bus alt_route",
    "book-shinshu-mountains": "terrain hiking",
    "book-south-africa-coast": "beach_access surfing",
    "book-africa-far": "wb_twilight explore",
    "book-guided-tours": "tour directions_walk",
    "book-film-camera": "photo_camera camera_roll",
    "book-sakhalin-route": "sailing east",
    "book-culture-shock": "psychology flash_on",
    "book-europe-regions": "wine_bar theater_comedy",
    "book-brazil-paraguay": "holiday_village south_america",
    "book-amish-country": "cottage yard",
    "book-american-south": "attractions map",
    "book-military-duty": "military_tech gpp_maybe",
    "book-russia-peoples": "groups language",
    "book-zen-and-pokemon": "self_improvement catching_pokemon",
    "book-watching-sports-japan": "sports_baseball stadium",
    "book-living-traditions": "festival music_note",
    "book-chaoshan": "theater_comedy emoji_food_beverage",
    "book-australia-story": "flag sailing",
    "book-old-japan": "castle church",
    "book-japanese-empire": "map history",
    "book-science-of-war": "shield extension",
    "book-hurricane-katrina": "cyclone thunderstorm",
    "book-making-of-england": "fort shield",
    "book-lost-cultures": "foundation search",
    "book-telling-history": "history_edu record_voice_over",
    "book-phlogiston": "local_fire_department science",
    "book-saffron": "filter_vintage spa",
    "book-mongols-and-ming": "temple_buddhist landscape",
    "book-africa-history": "account_balance public",
    "book-us-constitution": "gavel article",
    "book-nhl": "sports_hockey ice_skating",
    "book-puppet-history": "toys quiz",
    "book-spain": "explore anchor",
    "book-manipur-indonesia": "woman diamond",
    "book-governor-and-mogul": "sports_mma how_to_vote",
    "book-washington": "assured_workload groups",
    "book-science-gatherings": "biotech emoji_events",
    "book-how-machines-learn": "model_training memory",
    "book-tech-stories": "flight trending_down",
    "book-why-we-laugh": "sentiment_very_satisfied chat_bubble",
    "book-faith-and-jokes": "synagogue mood",
    "book-order-in-chaos": "polyline functions",
    "book-risky-business": "movie music_note",
    "book-science-meets-magic": "auto_fix_high science",
    "book-album-stories": "album piano",
    "book-art-outside": "museum gamepad",
    "book-science-for-all": "science groups",
    "book-farm-science": "egg fence",
    "book-racehorse": "emoji_events flag",
    "book-fast-and-slow-food": "lunch_dining schedule",
    "book-world-table": "ramen_dining language",
    "book-chocolate-and-staples": "cookie set_meal",
    "book-keeping-food-safe": "kitchen water_drop",
    "book-barossa-wine": "liquor directions_bike",
    "book-famous-universities": "school account_balance",
    "book-schools-worldwide": "backpack public",
    "book-learning-that-sticks": "lightbulb psychology",
    "book-products-and-pitches": "shopping_bag present_to_all",
    "book-managers-and-tycoons": "business_center paid",
    "book-business-communication": "forum mail",
    "book-indian-newspaper": "newspaper currency_rupee",
    "book-key-in-old-book": "vpn_key menu_book",
    "book-cat-letters": "pets mail",
    "book-message-from-tomorrow": "sms update",
    "book-small-apartment": "chair local_laundry_service",
    "book-first-solo-trip": "directions_bike sailing",
    "pick-trouble-on-trips": "luggage question_mark",
    "pick-streets-of-japan": "temple_buddhist help",
    "pick-on-the-road": "hiking terrain",
    "pick-food-stories": "ramen_dining bakery_dining",
    "pick-turning-points": "auto_stories hourglass_top",
    "pick-science-around-us": "rocket_launch star",
    "pick-how-computers-work": "computer memory",
    "pick-business-stories": "storefront trending_up",
    "pick-screen-and-stage": "theaters star",
    "pick-schools-and-learning": "school edit",
}

SWIFT = """
import AppKit
let args = CommandLine.arguments
for line in try! String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\\n") {
    let p = line.split(separator: "\\t").map(String.init)
    let image = NSImage(contentsOfFile: p[0])!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 600, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 900, height: 600))
    NSGraphicsContext.current?.flushGraphics()
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])!.write(to: URL(fileURLWithPath: p[1]))
}
"""


def icon(jar, name):
    xml = jar.read(f"images/material/icons/materialicons/{name}/baseline_{name}_24.xml").decode()
    return "".join(f'<path d="{d}"/>' for d in re.findall(r'android:pathData="([^"]+)"', xml))


def cover_svg(main, back, color, variant):
    r, g, b = (int(color[i:i + 2], 16) / 255 for i in (0, 2, 4))
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    # 同じジャンルでも並んだときに見分けられるよう、色相と明るさをずらす。
    h = (h + (variant * 0.07) % 0.2 - 0.1) % 1
    l = 0.27 + 0.05 * (variant % 3)
    s = min(0.46, max(0.3, s))
    def hexed(l):
        return "#" + "".join(f"{round(c * 255):02x}" for c in colorsys.hls_to_rgb(h, l, s))
    x, bx, cx = [(300, 560, 210), (330, -60, 690), (300, 500, 450)][variant % 3]
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="900" height="600" viewBox="0 0 900 600">
<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{hexed(l + 0.1)}"/><stop offset="1" stop-color="{hexed(l - 0.06)}"/></linearGradient></defs>
<rect width="900" height="600" fill="url(#g)"/>
<circle cx="{cx}" cy="330" r="330" fill="#ffffff" fill-opacity="0.08"/>
<g transform="translate({bx} 170) scale(17)" fill="#ffffff" fill-opacity="0.14">{back}</g>
<g transform="translate({x + 18} 45) scale(11.5)" fill="#ffffff">{main}</g>
</svg>"""


def main():
    out = ROOT / "content/output"
    series = json.loads((out / "lesson-series.json").read_text())
    picks = json.loads((out / "featured-lessons.json").read_text())
    colors = {c["id"]: c["colorHex"] for c in json.loads((ROOT / "content/masters/categories.json").read_text())
              if c["axis"] == "genre"}
    seen, jobs = {}, []
    with zipfile.ZipFile(JAR) as jar, tempfile.TemporaryDirectory() as tmp:
        for s in series + picks:
            if s["id"] not in MOTIFS:
                continue
            variant = seen[s["genreID"]] = seen.get(s["genreID"], -1) + 1
            if sys.argv[1:] and s["id"] not in sys.argv[1:]:
                continue
            a, b = MOTIFS[s["id"]].split()
            svg = Path(tmp, s["id"] + ".svg")
            svg.write_text(cover_svg(icon(jar, a), icon(jar, b), colors[s["genreID"]], variant))
            folder = ASSETS / f'{s["id"]}.imageset'
            folder.mkdir(exist_ok=True)
            (folder / "Contents.json").write_text(json.dumps(
                {"images": [{"filename": "cover.jpg", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}},
                indent=2) + "\n")
            jobs.append(f"{svg}\t{folder / 'cover.jpg'}")
        Path(tmp, "jobs.txt").write_text("\n".join(jobs))
        Path(tmp, "draw.swift").write_text(SWIFT)
        subprocess.run(["swift", f"{tmp}/draw.swift", f"{tmp}/jobs.txt"], check=True)
    # 表紙の指定は、絵柄を作ったシリーズだけ、そのIDに差し替える。
    for name in ("lesson-series.json", "featured-lessons.json"):
        text = (out / name).read_text()
        items = iter(json.loads(text))
        def swap(match):
            item = next(items)
            return match[1] + (item["id"] if item["id"] in MOTIFS else item["cover"])
        text = re.sub(r'("cover": ")[^"]*', swap, text)
        (out / name).write_text(text)
    print(f"{len(jobs)}枚")


if __name__ == "__main__":
    main()
