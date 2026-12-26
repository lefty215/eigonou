# 次の昇格の目安

協力した人の「昇格までに解いた文の数」を集め、みんなの平均を見せる。研究には使わない。**今は利用者に見えないように切ってある。**

## 決まっていること（2026-12-25、mats）
- 初めて昇格した直後に聞く。文面は「次の昇格まで、あとどれくらい？ ご協力いただくと、「次の昇格の目安」が見られるようになります。送るのはレベルと解いた数だけ。名前は送りません。」〔協力する〕〔今はしない〕
- 送るのは、読む・書くの別、レベル、昇格までに解いた文の数（間違えた文も含む）だけ。日数、途中経過、人や端末を見分ける番号は送らない。
- 協力した時点で、それまでの昇格の分も送る。30人集まるまでは「目安は集計中です。集まりしだい表示します」と出す。
- 受付はFirebase（`eigonou-6566a`）に置く。請求先は、Itelettaで契約済みのものにつなぐ。
- プライバシーポリシーは eigonou.iteletta.jp に置く。
- 請求先、App Check、ストアの申告、ポリシー、ドメインの手続きは後で行う。

## 仮の動き（確認待ち）
- 「今はしない」の人にはもう聞かない。設定からいつでも始めたりやめたりできる。やめたら送らず、目安も出さない。
- 下がってから上がり直しても数え直さない。あるレベルに初めて着いてから、初めてその上に着くまでの合計を、1人につき各レベル1回だけ送る。
- 1件ずつの記録は残さず、レベルごとの人数と文の合計（`promotionTotals/v1`）に足すだけにする。

## コード
- 受付：`functions/`（`guide.js` が計算、`index.js` が入口）。
- iOS：`Eigonou/PromotionGuide.swift`。Android：`ui/PromotionGuide.kt`。
- 数え方：`PracticeLevel.promotions`（両OS）。昇格の条件を変えたら `promotionTotals` の版を上げ、前の集計と混ぜない。
- 返事を受け取る前に通信が切れると、同じ昇格が2回数えられることがある。見分ける番号を送らないための割り切り。

## 出すときの準備
1. 請求先をつないでBlazeにし、受付プログラムを公開する。
2. iOS：FirebaseでApp Attestを登録し、Releaseのビルド設定に `CODE_SIGN_ENTITLEMENTS = Eigonou/Eigonou.entitlements` を足す（ファイルは用意済み。今はまだ使っていない）。
3. Android：FirebaseにAndroid版を追加し、`google-services.json` を `app/` に置く（2026-12-26に済み）。Play Integrityを登録する（まだ）。
4. プライバシーポリシーと、両ストアの申告を済ませる。
5. 両アプリの `isReleased` / `IS_RELEASED` を true にする。

## 手元で試す
本物のFirebaseにはつながらない。
```
firebase emulators:start --project demo-eigonou --only functions,firestore
```
- iOS（Debug）：環境変数 `EIGONOU_GUIDE_URL` に `http://127.0.0.1:5001/demo-eigonou/asia-northeast1/promotionGuide` を入れて起動する。
- Android（Debug）：`adb reverse tcp:5001 tcp:5001` のあと、`./gradlew installDebug -Peigonou.guideUrl=<同じURL>`。`10.0.2.2` ではつながらなかった（Android 17のローカルネットワーク制限と思われる）。
