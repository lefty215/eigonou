// ストアとnoteのリンクは、ここだけに書きます。
// "" の間は、どのページにも出ません。URLを入れると、置き場所のあるページすべてに出ます。
const LINKS = {
  appStore: "",
  googlePlay: "",
  note: "",
  // トップの「では、どうしたらいいのか」の、原理ごとの解説記事
  principle1: "", // 音声と意味を分ける
  principle2: "", // 短い時間で多くの英語を浴びる
  principle3: "", // 自分に合った難しさの文
  principle4: "", // 単語学習から離れる
  principle5: "", // 文はバラさない
};

for (const place of document.querySelectorAll("[data-link]")) {
  const url = LINKS[place.dataset.link];
  if (!url) continue;
  place.querySelector("a").href = url;
  place.hidden = false;
}
// どちらかのストアのリンクが入ったら「準備中」を消す。
if (LINKS.appStore || LINKS.googlePlay) {
  for (const place of document.querySelectorAll("[data-before-release]")) place.hidden = true;
}
