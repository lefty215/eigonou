# 英語脳 公式サイトの素案

このフォルダをサイトの公開ルートにする想定。HTML・CSS・JavaScriptと画像だけで動作します。Firebase Hostingへの公開とDNS設定は別作業です。

## ローカルで確認する

`website/` を公開ルートとするローカルサーバーを立てます。

```sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory website
```

- 公式サイトは <http://127.0.0.1:8080/>
- プライバシーポリシーは <http://127.0.0.1:8080/privacy/>
- トップの「読む練習を試す」は、3つのまとまりを順に表示してから理解度を確認する見本です。

## 公開前に確定する内容

- プライバシーポリシーの運営者の正式名称、適用開始日、保存期間の記載と、問い合わせ対応方法。問い合わせ先にはItelettaの公開窓口を仮採用したため、英語脳の窓口として使うことを確認する。
- リリース対象のiOS・Androidで、端末内保存、AdMobの設定、広告同意、Firebase SDK、App Check、「次の昇格の目安」の提供状態を確認し、ポリシーとストア申告を合わせる。
- 正式なApp StoreとGoogle Playの掲載URLが確定したら公式サイトに追加する。AdMobの公開に使う `app-ads.txt` はAdMobが発行した値で別途用意する。
- 公式サイトで採用する利用規約は別途確認する。
- 公開承認後に、ポリシーの素案表示と両ページの `noindex` を外し、アプリ内と各ストアから `https://eigonou.iteletta.jp/privacy/` にリンクする。

## 確認資料

- [App Store審査ガイドラインのプライバシー要件](https://developer.apple.com/app-store/review/guidelines/#privacy)
- [Google Playのユーザーデータポリシー](https://support.google.com/googleplay/android-developer/answer/10144311)
- AdMobのデータ開示 [iOS](https://developers.google.com/admob/ios/privacy/data-disclosure)・[Android](https://developers.google.com/admob/android/privacy/play-data-disclosure)
- [昇格目安の実装と公開手順](../docs/11_PROMOTION_GUIDE.md)
