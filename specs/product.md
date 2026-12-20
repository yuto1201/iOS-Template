# プロダクト方針

Status: 確定  
Version: 2.3
Date: 2026-10-05

## 1. 目的

個人で開発する新しい iOS アプリを、空の Xcode プロジェクトから毎回組み直すのではなく、仕様化・実装・検証・レビュー・リリースの共通部分を再利用できる状態にします。

テンプレートの価値は、機能コードの量ではなく、次の一貫性です。

- 未決事項を抱えたまま実装しない。
- アプリの目的・方向性と名前を確定した段階で、シンプルな画像生成候補からアプリアイコンを選び、最初のユーザー向けUIより先に組み込む。
- 取っ掛かりのないUIを一案の推測で作らず、必要な場合は比較可能な方向案からユーザーが選んだ後に実装する。
- Issue の塊を指定すれば、AI が独立性と依存関係を判断して止まらず進める。
- 各IssueはDelivery stageに応じた検証を完了し、`strict`または`release`では反対モデルレビューも完了してからマージする。
- 設定済みの個人用外部アカウント以外を使用しない。
- App Store 申請に必要な情報を後から探し直さない。

## 2. 想定利用者

- プロダクトオーナー: ユーザー本人
- 主開発者: Codex または Claude
- 外部操作実行者: Issueで指定されたCodexまたはClaude
- 反対モデル評価者: 主開発者ではない側のモデル
- 最終実機確認者: ユーザー本人

ClaudeとCodexは一般の仕様化、実装、検証、レビュー、設定済み外部操作を同等に担当できる。モデル固有の品質差を理由に全体を主従化せず、3D authoringだけを§5.1の限定例外として扱う。

## 3. 標準プラットフォーム

- UI: SwiftUI
- 言語: Swift
- 非同期処理: Swift Concurrency
- Unit Test: Swift Testing を優先し、既存 XCTest がある場合は併存を許可
- UI Test: XCUITest
- 対応端末: iPhone と iPad
- 対応言語: 日本語と英語
- 開発順序: 日本語iPhoneで主要機能を固め、英語・iPadの仕上げ後にリリース候補を4条件で確認する
- Xcode、Swift、iOS Deployment Target: アプリ開始時に最新の安定版と要件を確認して仕様に固定

テンプレート自体は特定の将来の Xcode や iOS バージョンを永続的に固定しません。バージョンはアプリごとの決定ログへ記録します。

### 3.1 新しいアプリの開始順序

新しいアプリのリポジトリは、このMacで`iOS-Template`をGitの履歴ごとコピーして作成します。GitHubのテンプレート機能は想定しません。ユーザーが渡す設計書と仕様書を基にアプリ固有の仕様を確定し、作成時にコピー元のテンプレートの基準commitを記録します（[D-073](decisions.md#d-073-新しいアプリはこのmacでios-templateを履歴ごとコピーして作る)）。作成手順は、このMacのユーザースキルとして用意します。作成した後は、機能開発より先に次の順序を完了します。

1. アプリの目的、対象ユーザー、中心的な価値と雰囲気をアプリ固有仕様へ確定し、Identity入力として表示名、Swift モジュール名、アプリ Slug、Bundle IDの4値を確定する。Deployment TargetはIdentity入力とは別のアプリ仕様として確定する。
2. Identity Bootstrap Issue と専用 Branch/worktree を作成する。
3. 共有 bootstrap ツールで、Xcode project、Target、Scheme、ソース、Test、設定、アプリ固有文書を一貫したIdentityへ変換し、`tools/setup-dedicated-simulators.sh`でそのリポジトリ専用のSimulator（`<表示名> iPhone 17 Pro`と`<表示名> iPad Pro 13-inch (M5)`）を作成する。
4. Build、Test、標準Simulatorマトリクス、反対モデルレビュー、Squash Mergeを完了する。
5. [アプリ内フィードバック](#45-アプリ内フィードバック)の準備として、フィードバック用の非公開リポジトリ、共通GitHub Appのinstall、アプリのCloudflare Worker、送信先hostを用意する。リポジトリの作成とdeployは外部操作として、そのアプリのIssueでユーザーの承認を得て行う。
6. Identity Bootstrapに依存するApp Icon IssueとSystem Experiences Planning Issueを作成する。両Issueはwrite-setが独立すれば並行できる。前者は同じ確定briefから画像生成したシンプルな2案を提示し、ユーザーが明示選択した1案だけをAppIconへ組み込む。
7. System Experiences Planning IssueでWidget、Live Activities、Dynamic Island、Controls、Siri／App Intentsの5面を個別評価し、各面を`adopt-now`、`defer`、`not-applicable`、`blocked:user`へ分類する。主要Feature Issueの計画・Claim前に結果を確定し、採用面のfoundation／surface実装依存を作る。
8. 変換済みIdentity、選択済みアプリアイコン、確定したsystem-experience計画を基準にアプリ固有仕様を確定し、続くnative UIごとに[条件付きUI Direction Gate](development-stages.md#11-適用判定)の明示指示と通常triggerを評価する。Identity bootstrap、アプリアイコン選択、system-experience計画自体は画面階層、navigationまたは主要flowを決めない。
9. [初回起動のオンボーディング](#46-初回起動のオンボーディング)（[D-099](decisions.md#d-099-初回起動のオンボーディングを全アプリ必須の標準機能にする)）の中身（伝える価値、質問と答えの使い道、許可の前置きの有無）をPhase 1のrelease briefで決め、その画面の方向をPhase 2のUI方向で決める。テンプレートの部品の既定の形はページ送り型（[D-102](decisions.md#d-102-初回起動のオンボーディングのui方向をページ送り型ob-aにする)）とする。オンボーディングのIssueは、質問の答えを使う機能のIssueより先に置く。
10. 最初のUI IssueはApp Icon Issueの完了後に進める。採用するsystem UIはSystem Experiences Planning Issueへ、UI Direction Gateに依存するUI Issueは選択結果を記録した仕様変更へ依存する。依存しない非UI Issueは並行して進められる。

アプリ固有の`specs/product.md`と`specs/acceptance.md`がともに**確定**するまでは、Feature Issueを実行に移さない。両仕様のいずれかが未作成、提案、未決、またはIssueの受け入れ条件と矛盾する場合、選択された実行モデルはIssueを`blocked:user`にし、Branch/worktree作成と実装を始めずにユーザーの確定を求める。

現在のユーザーが対象範囲のHTML比較を明示的に求めた場合は、既存方向の有無にかかわらず同Gateを最優先で実行する。現在の明示省略は、その現行性、scope、権限、理由が明確で比較指示と矛盾しないときだけ通常判定を上書きし、曖昧または矛盾する場合は依存UIを`blocked:user`とする。それ以外は、exact hierarchy／flowを覆う確定方向があればconfirmed-direction reuse、覆う方向がなく対象方向が未確定かつ最初のユーザー向けUI、最上位navigation／information hierarchyの新設・変更、主要flowの大幅な再設計のいずれかならGate、方向未確定かつ構造triggerなしならAcceptance criteriaがhierarchy、navigation、primary-flow interactionを決めない範囲だけbounded direction-neutralとする。coverage、triggerまたはneutralityが曖昧ならGateを実行する。

Gateは一つの確定briefから2–3案のHTML比較を提示し、ユーザーによる単一案または正確なhybridの明示選択をアプリ固有仕様と追記型Decisionへ確定する。共通記録は対象scope、artifact path／revision、提示bytesのexact SHA-256、採用・不採用要素、対象screen／state、native適応範囲を含む。単一案はselected concept IDを、hybridは全採用要素からsource concept IDへのexhaustive mappingを含み、selected／base concept IDはユーザーがbaseを明示した場合だけ含む。HTML自体は判断補助であり、製品仕様、pixel仕様、SwiftUI実装、Simulator検証証拠の正本にはしない。

cutover後にClaimするcontractは、既存のAcceptance criteria全体でexactly oneの有効なroute宣言を持つ。一つのAcceptance criterion本文の先頭（`AC-*:`の直後）をexact `UI-direction route: <route>; Scope: <nonempty>; Reason: <nonempty>`で開始し、`<route>`は`comparison`、`explicit-skip`、`confirmed-direction reuse`、`bounded direction-neutral`、`not-applicable`のいずれかだけとする。route固有の適用事実はReasonの後へ続けてよく、prefixに一致しない偶発的なroute語は宣言として数えない。`confirmed-direction reuse`はUI方向anchor、`bounded direction-neutral`はproduct／behavior anchor、`explicit-skip`はproduct／spec／Decision anchorを`Spec anchors`へ置き、`comparison`は選択spec／Decisionを`Spec anchors`、専用IssueをDependenciesへ置く。UI Issueの3 field `UI verification`はlive guidanceであり、封印済みcontract fieldの代わりにしない。

cutover後にClaimするIdentity bootstrapと純粋な非UI作業はnot-applicable routeであり、確定済みUI方向anchorを必要としない。`UI verification`本文はexact `Not applicable`だけとし、対象scopeと非UIである理由をGoal／In scope等へ記録し、一つのAcceptance criterion本文を`UI-direction route: not-applicable; Scope: <nonempty>; Reason: <nonempty>`で開始して、関連する確定済みproduct／spec anchorを`Spec anchors`へ記録する。それらに依存する後続UIだけをGate判定する。

route宣言の導入cutoverは`2026-09-06T00:31:41Z`である。封印済みcontractの`fetchedAt`がこれより前で、Acceptance criterion本文がexact `UI-direction route:` prefixで始まる宣言候補がゼロの場合だけpre-D-030 legacyとし、routeやHTMLを遡及要求せず元の封印済みAC／spec／evidenceを検証する。cutover前でも候補が一つ以上あれば通常検証へ進み、候補がexactly oneで許可routeと非空Scope／Reasonを持つ完全な宣言でなければrejectする。cutoverと同時刻以降のcontractとcutover後のpre-Claim Issueにも同じexactly-one／完全性を必須とする。legacy contractは変更・再封印せず、prefix外のroute語は候補や非legacy判定に使わない。

テンプレートリポジトリ自身には将来の実アプリ名を固定しません。GitHub上のリポジトリ名はテンプレートをコピーしてリポジトリを作成するときに決め、bootstrapツールは認証済みリモート名変更を行いません。

テンプレートの更新は、既存のリポジトリとテンプレートを未適用のリポジトリへ、差分レポートと承認済みの適用計画で取り込みます。計画の承認は原則ユーザーが行い、ユーザーが指定したときだけCodexが行います。取り込みではIdentity変換を再適用し、アプリ側の変更を上書きせず、取り込み先専用のSimulatorを保ちます（[D-074](decisions.md#d-074-テンプレート更新を差分レポートと承認済みの計画で取り込む)）。取り込みは、開発中のアプリからテンプレートを参照する入り口と、テンプレートから取り込み先を指定する入り口のどちらからでも始められます。どちらの場合も、取り込み先のアプリで取り込みだけの単独のIssueとして進め、ほかの作業中には取り込みません。基準commitの記録がないアプリでも、各ファイルをテンプレートの全履歴の版と1バイト単位で比べて出どころを判定し、適用の前に不足、重複、アプリ独自の改造、先に必要な整理を分析します。取り込んだ後は、取り込んだtoolのtest、アプリのBuild、重要なUnit Test、日本語iPhoneのSmoke Testで、アプリが壊れていないことを確かめます（[D-078](decisions.md#d-078-テンプレートの取り込みに2つの入り口を設けファイルごとの出どころと事前の分析で判定する)）。

### 3.1.1 System Experiences Planning Gate

新しいアプリはIdentity bootstrap完了後かつ主要Feature Issueの計画・Claim前に、[`ios-system-experiences`](../.agents/skills/ios-system-experiences/SKILL.md)を使う専用の非UI planning Issueを完了する。mandatory evaluationとoptional adoptionを分け、Widget、Live Activities、Dynamic Island、Controls、Siri／App Intentsの5面すべてに明示decisionを持たせる。空欄、暗黙の非対応、共有frameworkを理由とした自動採用は許可しない。

採否はPhase 1のrelease scope判断、採用面のtarget／extension／共有domain action／data／privacy／更新／検証設計はPhase 2へ属する。`adopt-now`だけを実装Issueへ分割し、`defer`は現在releaseへの影響と再評価trigger、`not-applicable`は製品根拠と代替導線、`blocked:user`は判断に依存して停止するIssueを記録する。最終判断はユーザーがrelease revisionへ束縛して行い、未決面と無関係な非UI作業は継続できる。

App Icon Issueとは独立なら並行できる。採用するsystem UIのIssueはplanning Issueへ依存し、別途UI Direction Gateとnative検証を通す。既存生成済みアプリへ遡及適用せず、ユーザーが再評価を求めた場合または記録済みtriggerが成立した場合だけ再実行する。TemplateAppへWidgetKit、ActivityKit、App Intents、extension、entitlement、App Group、APNs設定を先行追加しない。

### 3.2 アプリアイコン

アプリの目的・方向性とIdentityが確定し、Identity bootstrapが完了したら、[App Icon skill](../.agents/skills/app-icon/SKILL.md)を使う専用Issueを最初のユーザー向けUI `shape`より先に完了する。表示名、目的、対象ユーザー、中心的な価値、雰囲気、色の希望・除外、視覚的な比喩を一つの確定briefへまとめ、同じ条件で意味の異なるシンプルな画像生成候補をexactly 2案作る。

既定は、一つの認識しやすい主題、単純な背景、少ない形と色、十分な小サイズ判別性を持つ構成とする。文字、イニシャル、数字、スクリーンショット、Apple製品の複製、第三者mark、watermark、焼き込んだ角丸mask、細かい装飾を含めない。現在のApple公式ガイダンスを生成直前に確認し、正方形1024 x 1024、実透明pixelなし、system mask前提のPNGとして扱う。

ユーザーがstable concept IDを一つ明示選択した場合だけ採用する。組合せや重要な修正は提示済みbytesを上書きせず新revisionとして再生成し、再度一案を選択する。候補は`.artifacts/app-icon/<revision>/`の判断補助であり、選択済みPNG、Asset Catalogの`Contents.json`、sanitizedな`Config/app-icon.json`だけを同じcommitへ含める。選択は画面階層、navigation、主要flowを承認せず、[UI Direction Gate](development-stages.md#11-適用判定)を満たしたことにもならない。

最初のユーザー向けUIだけがApp Icon Issueの完了を依存に持つ。選択待ちは`blocked:user`とし、domain、dataその他の独立した非UI作業は継続できる。

採用済みアイコンを後のreleaseで変える場合は、初回App Icon Issueとは別の差し替えIssueで行う。新revisionの候補からユーザーが一案を明示選択し、直前の採用記録を追跡できる形で置き換える。ユーザー提供画像を編集元にする場合は、ユーザーが権利を持つことの明示確認を必須とし、参照画像をGitへ入れない。第三者mark、識別可能な人物の顔、文字を含めない既定条件は差し替えでも維持する。外部サイトやApp Store Connectに掲載したアイコンの更新は、別Issueへ引き継ぐ。

差し替えでは、ユーザーが完成済みのアイコン画像を明示的に渡し、そのまま採用すると指示した場合だけ、新しい生成の候補を作らずにその画像を採用できる（[D-083](decisions.md#d-083-採用済みのアプリアイコンをユーザーが用意した完成済みのアイコンへそのまま差し替えられるようにする)）。ユーザーがその画像をアプリアイコンに使う権利を持つことの明示確認を必須とする。文字、第三者mark、識別可能な人物の顔、watermark、焼き込んだ角丸maskを含めない条件とAppleの画像の要件は守り、一つの主題や少ない形と色という構成の既定は求めない。初回の採用は、上記のとおり生成の2案から選ぶ。

### 3.3 日本語iPhone優先の機能開発

Identity/bootstrap完了後の通常機能開発は、まず`shape`で日本語iPhoneの主要導線と重要ロジックを操作可能にする。承認された形に必要な英訳、iPad最適化、Dark Mode、Dynamic Type、VoiceOver、44pt、復旧、性能などは、問題ごとの狭い`harden` Issueで進める。`release`で日本語・英語 × iPhone・iPadと提出前品質を完全確認する。最初から文字列管理、可変レイアウト、データ・権限・課金の安全な土台を維持し、最終的な対応範囲は減らさない。

段階別の完了条件、harden Issueへの分離、危険度と検証範囲の分離は[段階的開発仕様](development-stages.md)を正とする。shapeは明示した`iphone-ja`のcanonical検証で完了できるが、release-readyとは扱わない。hardenは`targeted`、release、stage未指定の既存Issue、Foundation・Identity/bootstrapは`full`を維持する。

## 4. データ方針

データベースが不要なアプリに外部データベースを導入しません。

- 端末内だけで成立する場合: SwiftData、UserDefaults、Keychain、ファイル保存から要件に合うものを選ぶ。
- 認証、同期、共有、サーバー側データが必要な場合: Supabase を標準とする。
- Supabase のリモート操作: 実行モデルが設定済みOrganization／Projectを確認したうえで行う。
- Supabase のスキーマ正本: `supabase/migrations/*.sql`。
- Supabase のserver側の処理: Edge Functionを使う場合は、承認のある`strict`のIssueで、列挙したfunctionだけを設定済みのProjectへdeployする（D-088）。秘密の値はユーザーが設定する。
- iOS アプリに渡せる鍵: Project URL と Publishable Key のみ。
- Secret Key、旧 `service_role`、管理権限のある鍵: iOS アプリへ入れない。

### 4.1 条件付きAdMob収益化

Google Mobile Adsは全アプリの標準依存にせず、派生アプリの確定仕様が広告収益化を明示採用した場合だけ有効化する。採用前に、対象画面と配置、広告対象外とするユーザーまたは権利、対象年齢／地域、データ利用とprivacy申告、対象release revisionを確定する。これらが未決または矛盾する間は、有効化を`blocked:user`とする。

既定の採用範囲は、UMPによる同意更新／必要form／privacy optionsと、非trackingのanchored adaptive bannerだけとする。ATT promptは表示せず、Publisher first-party IDは無効とする。personalized ads、tracking、IDFA／ATT、interstitial、native、rewarded、app openその他の広告形式は、利用者価値、年齢、同意、データ収集、Apple／Google申告への影響を分離した新しいDecisionとIssueで明示承認しない限り含めない。

有効化入力は、アプリIdentity／Deployment Target、対象年齢／地域、実行時にGoogle／Apple公式sourceで再確認したSDK版と対応Xcode／iOS、Debug用Google demo identifier、Release用のアプリ固有production App ID／Banner Unit ID、配置／eligibilityのsource of truth、アプリ内privacy options入口、SKAdNetwork／privacy／App Store申告の対応を含む。参照した公式URL、取得時刻、採用versionと判断結果を有効化記録へ残す。未有効化の`TemplateApp`と生成直後の派生アプリは、Google Mobile Ads SDK／package、AdMob設定、identifier、広告sourceを持たず、有効化しない場合の出力を不変とする。

バナーは画面下端（`safe-area-bottom`、既定）または上端（`safe-area-top`）のsafe areaに固定し、中身に重ならない専用の枠に置き、スクロールで動かさず、navigation bar、tab bar、ボタンのすぐ横に置かない。Googleのanchored adaptive bannerは上端と下端のどちらにも固定でき、禁止されるのは中身への重なり、スクロールでの移動、誤タップを招く操作要素の隣の配置であるため、上端も受け付ける（#375）。

対象年齢の下限は16歳とする（D-087）。`childDirected`と`underAgeOfConsent`は`false`だけを受け付け、それ以外は変更の前に止める。18歳未満を含むアプリは、広告の内容のレーティングの上限をT（12+向け）以下に制限する。有効化の入力の検査とレーティングの上限は#398で実装する。

DebugはGoogle公式demo identifierのみ、UI Testはネットワークと実SDK requestに依存しないoffline fixture、Releaseは確認済みproduction identifierのみを使う。欠落、demo／productionの混在、対象configurationとidentifierの不整合は配信前に拒否する。offline fixture、Google demo smoke、AdMob remote state、productionのApp Store readiness／配信状態は別の証拠とし、一つの成功から他を推測しない。

AdMob Consoleでのaccount／app／ad unit作成、契約・支払・税務情報、consent message公開、app-ads.txt公開、production identifier取得、App Store Connectの保存／提出はこの採用に含めない。それぞれに明示的なIssue contract、設定済みaccount／target、必要なユーザー承認とreadbackを要求する。決定の経緯は[D-057](decisions.md#d-057-広告収益化を非trackingの条件付きadmob統合として採用する)を参照する。

### 4.2 条件付きStoreKit非消耗型権利

StoreKitとIn-App Purchaseは全アプリの標準依存にせず、派生アプリの確定仕様が買い切りの非消耗型商品（例: 広告非表示）を明示採用した場合だけ有効化する。採用前に、商品種別、付与する権利、product IDの命名、価格tier、対象storefront、Family Sharingの可否、対象年齢、Offer Codeを使うかどうかを確定する。これらが未決または矛盾する間は、source／projectを変更せず`blocked:user`とする。

購入済みとする根拠は、StoreKit 2がverifiedと判定し、失効していないtransactionだけとする。pending、利用者による取消、unverified、失効済みのtransactionは購入済みにしない。アプリ独自の保存値を権利の正本にせず、起動時とforeground復帰時にcurrent entitlementを再確認し、transaction updatesを継続して監視する。確認できない場合や、購入・復元・Offer Code redemptionの成否が曖昧な場合は、権利を推測して付与しない。

復元（App Store sync）とOffer Code redemption sheetは、利用者が明示的に操作した場合だけ起動する。起動、画面表示、ネットワーク回復などを契機に自動実行しない。

広告非表示に使う場合、StoreKit側は広告非表示権利のsource of truthだけを提供する。広告のconsent、表示対象画面、eligibility判定は[条件付きAdMob収益化](#41-条件付きadmob収益化)の側に残し、StoreKit側から広告SDKの初期化やrequestを行わない。

Debug／UI TestはStoreKit configuration fileとnetwork-free fixtureで決定的に検証する。StoreKit Testingの成功、sandboxでの購入、App Store Connectのproduct状態、審査結果は別の証拠とし、一つの成功から他を推測しない。App Store Connectでのproduct作成、価格、税務、契約、IAP審査提出、Offer Code発行はこの採用に含めず、それぞれに明示的なIssue contract、設定済みaccount／target、必要なユーザー承認とreadbackを要求する。自動更新subscription、消耗型、server-sideのtransaction検証、独自purchase serverは、新しいDecisionとIssueで明示承認しない限り含めない。決定の経緯は[D-064](decisions.md#d-064-非消耗型の買い切り権利を条件付きstorekit-2境界として定める)を参照する。

### 4.3 SwiftDataによる端末内永続化

端末内だけで成立する派生アプリがSwiftDataを選んだ場合は、利用者のデータを黙って失わないことを優先する。store URLを明示し、同期の採用が確定するまでCloudKit連携を明示的に無効にする。同期が必要ならSupabaseを標準とする。Unit／UI Testはin-memoryまたは一時directoryのcontainerを使う。

storeを開けないときは、自動削除、別fileへの置換、空storeでの起動をせず、再試行できる復旧画面を表示する。記録するのは失敗原因の分類だけとし、store内容、個人情報、file pathを含めない。保存する時機を明示し、保存失敗は利用者へ表面化する。失敗時はその操作だけを取り消し、context全体を無差別にrollbackしない。

最初の公開（TestFlightまたはApp Store）後に初めてmodelを変更する前に、versioned schemaとmigration planを導入し、旧schemaの永続化fixtureから開くmigration testをそのIssueの完了条件にする。TemplateApp自体にはSwiftDataやsample modelを追加しない。決定の経緯は[D-067](decisions.md#d-067-swiftdataを選んだ派生アプリのデータ非破壊境界を定める)を参照する。

### 4.4 条件付きローカル通知

ローカル通知は全アプリの標準依存にせず、派生アプリの確定仕様が期日リマインダー等として明示採用した場合だけ使う。採用前に、通知の目的、発火条件、既定のon／off、permissionを求める画面と操作、表示してよい情報を確定する。未決または矛盾する間はsourceを変更せず`blocked:user`とする。

permissionは起動直後に要求せず、利用者が通知を有効にする操作をしたときだけ要求する。未決定、拒否、許可を区別して表示し、拒否された後はシステム設定のアプリ通知画面への導線だけを出す。予約はアプリが所有するrequest identifierのprefixに限って削除・再登録し、所有外のrequestに触れない。OSのpending上限（Apple公式の現行値を作業時に確認する）から所有外のrequestを差し引いた範囲で予約し、入りきらない分は部分予約として報告する。同時の再予約要求は結合し、時刻とtimezone／calendarの変更時に再計算する。lock screenに出る本文へ金額、個人情報、秘密を含めない。

ローカル通知はSystem Experiences Planningの5面に含めない独立した条件付き能力であり、D-051の対象を変えない。remote push、通知service extension、Live Activities／Widgetはこの採用に含めない。決定の経緯は[D-068](decisions.md#d-068-ローカル通知を派生アプリの明示採用時だけ使う条件付き能力として定める)を参照する。

### 4.5 アプリ内フィードバック

全アプリは、利用者がアプリから匿名で不具合や要望を送れる機能を標準で持ちます。テンプレートのアプリにも入っています。送ったフィードバックは、アプリごとのCloudflare Workerが、共通のGitHub Appを使って、アプリごとの非公開リポジトリ`<GitHubのlogin>/Feedback-<moduleName>`にIssueとして登録します（D-104）。Workerの名前は`<appSlug>-feedback`です。アプリには秘密値を置きません。

- 送る内容は、種類（不具合・要望・その他）、本文（1〜2000文字）、アプリのversionとbuild、OSのversion、端末機種、言語だけです。アプリのデータと連絡先は送らず、返信の手段も持ちません。リクエスト全体は8KBまでです。
- Workerは、送信元IPごとに60秒に1件、全体で1日100件まで受け付けます。IPアドレスは回数制限にだけ使い、IPアドレスと本文は保存もログもしません。Issueのlabelは`feedback`と種類です。
- 画面は、入口から開くsheetで種類と本文を入れて送ります。送信中、完了、失敗（通信なし、回数制限、サーバーエラー）を示し、失敗したときは本文と種類を残して再送できます。完了と失敗の表示へVoiceOverのフォーカスを移します。送信先が設定されていないビルドでは入口を出しません。
- テンプレートのアプリには設定画面がないため、入口をルート画面に置きます。各アプリは、自分の設定画面のサポート欄へ移します。
- 本文は「カスタマーサポート」、端末情報は「その他の診断データ」として、ユーザーに関連付けず、トラッキングなし、目的はアプリの機能として、`PrivacyInfo.xcprivacy`とApp Store ConnectのApp Privacyに申告します。プライバシーポリシーにも書きます。
- 新しいアプリでは、作成時にフィードバック用リポジトリとlabel、共通GitHub Appのinstall、Workerのsecretの登録とdeploy、送信先hostの設定を行います。GitHub Appの作成（一度だけ）、install、署名鍵の発行はユーザーが行います。

決定の経緯は[D-076](decisions.md#d-076-アプリ内フィードバックをアプリごとのcloudflare-worker経由で非公開のgithub-issueに登録する標準機能とする)を参照してください。

### 4.6 初回起動のオンボーディング

全アプリは初回起動のオンボーディングを持ちます（[D-099](decisions.md#d-099-初回起動のオンボーディングを全アプリ必須の標準機能にする)）。テンプレートの共通の部品`TemplateApp/Features/Onboarding/`は、`OnboardingConfig.json`で宣言したページ（価値の説明、選択肢、許可の前置き、完了）を、次の「ページ送り型」で出します。この方向は、比較`.artifacts/ui-direction/onboarding/2026-11-01-r1/comparison.html`（revision `2026-11-01-r1`、提示したbytesのSHA-256 `dbb72801d0bf453a92a99544033ffea0785c72161b206b3a83064733426227e8`）から、ユーザーが単一案`OB-A`を明示して選んだものです。

- 範囲：テンプレートの共通のオンボーディングの、情報の階層、移動、状態の見せ方。ページの中身（伝える価値、質問と答えの使い道、許可の前置きの有無）は、各アプリのPhase 1で決めます（D-099）。
- 形：全ページを同じ形の全画面ページとして順に並べます。各ページは、上に戻るとSkip、中央に絵または記号、見出し、短い本文、下にページの点と主ボタンを置きます。1枚で伝えることは1つにします。
- 戻るとSkip：完了以外の全ページにSkip、2枚目以降の全ページ（完了を含む）に戻るを置きます。
- 移動：横のスワイプとボタンの両方で進み、戻ります。ただし選択肢のページでは前へ進むスワイプを止め、主ボタンでだけ進みます。
- 選択肢：1ページに1問とし、選択印のついた行のリストで答えます。未選択の間は「次へ」を押せず、Skipでだけ抜けられます。比較では1つを選ぶ形だけを示したので、複数を選ぶ質問はこの方向に含めず、必要なアプリがそのアプリのIssueで決めます。
- 許可の前置き：「通知を許可する」でシステムの許可ダイアログを出します。「今はしない」ではダイアログを出さずに次のページへ進みます。ダイアログで拒否されたら、同じページに「設定アプリからいつでも変えられる」注記を出し、主ボタンを「次へ」にして先へ進めます。
- 完了：主ボタン「はじめる」で完了を記録し、アプリのルート画面へ進みます。
- Skip：答えは未回答のまま、通知の許可は求めず、完了を記録してルート画面へ進みます。
- 対象の画面と状態：初回（1枚目）、選択肢・未選択、選択肢・選択済み、許可の前置き、許可を拒否した後、完了、Skipした後。
- accessibility：ページの点は飾りとし、進み具合は「4ページ中2ページ目」のように文字でVoiceOverに読ませます。選択中の行に選択の状態を付けます。スワイプに頼らず、ボタンで同じ操作ができるようにします。Dynamic Typeで文が長くなったときは絵を縮め、ページの中をスクロールできるようにして、主ボタンを画面の中に残します。操作は44pt以上、文言は日本語と英語です。
- 採用しない要素：`OB-B`（質問中心のステップ型）の進み具合のバー、ボタンだけの移動、大きなカードの選択肢、通知の見本、完了での答えの要約。`OB-C`（1枚目＋画面の上のヒント型）のホームの上の吹き出しとシート。
- nativeへの変え方：HTMLの色、寸法、CSSのpixelを写さず、選んだ階層、移動、状態をSwiftUIの部品へ翻訳します（例：ページの配列と現在の位置、ページ式の`TabView`、戻るとSkipは上、主ボタンは下のsafe area）。iPadでは中央の幅を絞った列に同じ順序で置きます。切り替えのアニメーション、Reduce Motionのときの動き、絵の中身は、部品の実装（#483）と各アプリで決めます。

部品を作るIssue（#483）は、comparison routeでこの節と[D-102](decisions.md#d-102-初回起動のオンボーディングのui方向をページ送り型ob-aにする)を参照します。HTMLは選択を助けた作業用の資料で、仕様の正本やpixelの仕様ではありません。

### 4.7 評価のお願い

全アプリは、評価をお願いする2つの機能を標準で持ちます（[D-103](decisions.md#d-103-評価の依頼を全アプリの標準の機能にし自分で評価するボタンを加える)）。外すのは、ユーザーが明示した場合だけです。

- たまに評価をお願いするポップアップ（#383）。利用者が目的を果たした「成功の瞬間」（記録を保存した、タスクを完了した、など）の直後に、条件を満たしたときだけ聞きます。各アプリは機能の計画で成功の瞬間を1つ以上決め、そこで`recordSignificantEvent()`を呼び、`minimumSignificantEvents`を1以上にします。
- 自分で評価するボタン（「このアプリを評価する」）。押すとApp Storeアプリの「レビューを書く」ページ（`https://apps.apple.com/app/id<App ID>?action=write-review`）を開きます。Appleの評価ポップアップ（`requestReview`）は呼びません。
- App StoreのApp ID（数字）は`ReviewPromptConfig.json`の`appStoreId`に置き、App Store Connectにアプリを登録したら入れます。空、または数字でない値のビルドでは、ボタンを出しません。
- テンプレートのアプリには設定画面がないため、ボタンをフィードバックの入口（4.5）と同じくルート画面に置きます。各アプリは、自分の設定画面のサポート欄へ移します。
- アプリ独自の星の画面、評価と引き換えの見返り、満足した人だけを評価へ送る作りは作りません（App Store審査ガイドライン5.6.1）。

## 5. 音声素材方針

テキスト読み上げ、スピーチ変換・文字起こし、効果音、音声分離、音楽、画像、動画が受け入れ条件に必要な場合、CodexまたはClaudeが共有のElevenLabsメディアスキルを使用します。

新しいアプリの必須アプリアイコンはこの汎用メディア経路ではなく、§3.2のbuilt-in画像生成と`app-icon` skillを使う。アプリアイコンのためだけにElevenLabs account、SDKまたはprovider接続を有効化しない。

- 外部生成の実行前に、実行モデルが設定済みAccount／Workspaceとentitlementを照合する。
- 処理前に用途、入出力、長さ・寸法、言語・Voice、ループ、権利・同意、保持方針、ライセンス記録先をモードに応じて仕様化する。
- 音声は試聴・内容・音量・ループ境界、文字起こしは内容・話者・時刻、画像・動画は寸法・時間・表示品質を検証する。
- `paid_plan_required`、権限拒否、moderation、著作権拒否、課金成否が曖昧な要求は自動再試行せず、`blocked:ops` または `blocked:user` として止める。
- 生成・変換・アップロードに使う素材の権利または同意が確認できない場合は処理しない。
- メディアが不要なアプリにはElevenLabs SDKやメディア生成パイプラインを追加しない。

### 5.1 3Dモデル制作方針

3Dモデルを使う場合は、モデルの複雑さで作成の経路を選びます。3D作業は共有の[`ios-design-3d-asset`](../.agents/skills/ios-design-3d-asset/SKILL.md)へrouteします（[D-082](decisions.md#d-082-3dモデルの作成経路をモデルの複雑さで選ぶ)）。

- ごく単純な形（箱、円柱、球のいくつかの組み合わせと単色）は、ClaudeがBlenderで直接作れます。
- 単純なモデルと部品の単純な動きは、Codexの`gpt-6.1-sol`（reasoning effort `xhigh`）が参照画像を作り、Claudeが評価して修正をやり取りした後、その画像を添えてCodexの`gpt-6.3-astra`（reasoning effort `xhigh`）がBlenderでモデルを作り、Claudeの評価と修正を繰り返します。参照画像とモデルの繰り返しはそれぞれ5回までとし、超えたらユーザーが続けるかTripoへ切り替えるかを決めます。
- 複雑で高い品質が必要なモデルと骨格で動くモデルだけを、ユーザーまたはClaudeがブラウザでTripoを操作して作ります。生成した画像とマルチビュー生成から作り、生成数を4にし、不完全ならまず無料の部分修正を使います。ログイン、プランや課金の変更、認証情報の入力はユーザーが行い、Claudeはユーザーのログイン済みsessionで操作します。クレジットを使う操作は毎回ユーザーの承認を得ます。

AIは形、部品の数、テクスチャの写実さ、動きから経路を提案し、どちらとも言えないものだけユーザーに確認します。一式で作るときは、画風の基準の画像をユーザーが選んでから各モデルを作ります。アプリに入れるモデルの目安は、小物で三角形5,000以下・テクスチャ1024px・USDZ 2MB以下、主役で三角形30,000以下・テクスチャ2048px・USDZ 10MB以下です。

どの経路で作ったassetも、GLB／USDZ等の形式検証、アプリへの統合、RealityKit実装、Build／Test、視覚確認、レビューは従来どおり行います。3Dを含むIssue／PR証拠には、authoringの経路（`claude`、`codex`、`tripo`）と選んだ理由を記録し、経路を確認できない生成物を成果として承認しません。

## 6. App Store 方針

ルートの `App Store/` に、申請時に必要な情報を一括管理します。

- `metadata/`: アプリ名、サブタイトル、説明、キーワード、カテゴリ、年齢区分メモ
- `legal/`: プライバシーポリシー、利用規約、サポート情報
- `review/`: App Review 向け説明、テストアカウント手順、審査上の注意点
- `screenshots/`: 端末・言語別の最終素材
- `release-notes/`: バージョン別更新内容
- `submission/`: 申請前チェックと提出結果。秘密値は含めない

申請文面と画像はCodexまたはClaudeが作成・検証し、App Store Connectへの認証済み入力もIssueで指定された実行モデルが行います。公開App Store Connect APIで扱える保存、build upload、TestFlight配信、提出、readbackは[固定版`asc` adapter](architecture.md#72-app-store-connect-api-adapter)だけで行い、公開APIで扱えないApp Privacy申告だけを既存のauthenticated browser sectionに残します。法的文書はテンプレートの雛形をそのまま公開せず、アプリのデータ利用実態に合わせて確定します。

原稿の`draft`（offline準備）、`save`（確認済み項目だけのremote保存）、`ready`（完全素材の監査・seal）、`submit`（明示許可された審査提出）を分ける。スクリーンショット、build、法務が未完成でも、独立した一般説明文の確認と保存を進められる設計とし、未確定項目を空文字で消したり、画像を勝手に生成・uploadしたりしない。保存にも正しいTeam/App/Bundle/version/locale、Issueのoperation・executor、秘密保護が必要である。Saveが公開ページを更新する場合や効果が不明な場合は、私的な下書き保存とみなさず対象操作を止め、公開影響を含む必要な許可を確認する。

入出力・部分結果・再開は[metadata保存契約](../docs/agent-contracts/appstore-submission.md#operation-modes-and-selective-metadata-save)を正とする。#52は仕様と既存skillのroutingだけを変更し、専用save entrypointは[後続実装](architecture.md#92-原稿保存と正式提出の分離)の#132が完了するまで使用できない。現在の提出scriptの完全package要件を回避して手動入力する許可ではない。正式提出には従来の全画像・build・申告・法務承認・release audit・明示提出許可を維持し、部分保存記録を提出証拠に流用しない。

### 6.1 AppLibraryでの法務ページ公開方針

- `https://yutodev.com/apps/` はAppLibraryのアプリ一覧の入口とする（2026-11-14 までは `app.yutodev.com`、今は転送だけ。D-105）。開発したアプリを一覧へ掲載し、そこから各アプリのWebサイトへ案内する。そのアプリサイト内にプライバシーポリシーと利用規約を用意し、必要なサポート情報も案内する。
- Webページは`yuto1201/Web-yutodev`をCloudflare Pagesで公開し、ドメインとDNSもCloudflareで管理する（D-105）。
- 各アプリの `App Store/` は申請情報・法務原稿の正本として維持する。申請準備でプライバシーポリシーや利用規約の作成・更新が必要になったら、この方針に従い、実装とデータ利用実態に合う原稿をアプリサイトの公開版へ反映する。必要文書とEULAの扱いは、その時点のApple要件とアプリの機能・課金方式を確認して判断する。
- 法務ページの公開URLは、プライバシーポリシーを`https://yutodev.com/apps/<appSlug>/privacy/`、利用規約を`/apps/<appSlug>/terms/`、サポートを`/apps/<appSlug>/support/`とする。`<appSlug>`は`Config/app-identity.json`の`appSlug`（例：`sublog`）で、日本語と英語は同じページ内で切り替え、言語ごとに別のURLを作らない（[D-072](decisions.md#d-072-法務ページをappyutodevcomappsappslugの下に置く)、hostと依頼先は[D-105](decisions.md#d-105-法務ページの公開先をyutodevcomappsappslugとyuto1201web-yutodevに改める)）。Web-yutodev内のファイル配置、Cloudflare Pagesの設定、ルーティングの実装はWeb側で決める。
- 公開前でも、独立した通常のアプリ開発、データ利用の棚卸し、法務原稿の下書きは継続できる。仮URL、一覧トップURL、ローカルファイルを正式な法務ページURLとして登録しない。
- 公開・申請前に、ユーザーが指定した各ページの公開URL、ログイン不要での到達性、公開本文と確認済み原稿・プライバシー申告の一致、アプリ内リンクと申請情報の整合を確認する。初回の法務内容に対するユーザー承認は引き続き必須で、この公開方針への合意を法務本文への承認として扱わない。
- 原稿が確定したら、アプリrepositoryから`yuto1201/Web-yutodev`向けに、掲載する内容を記載した作成依頼Issueとして、source Issue／Head、英語・日本語のsupport／privacy／terms原稿とdigest、実装・データ利用・広告・課金の事実、承認済みroute、期待する返却値を含むcopy-ready Issue本文を生成する。作成前にopen／closed Issueを重複確認し、許可されたaccount／target／operationで一度だけ作成してtitle／body／URL／stateをreadbackする。ユーザーがWeb実装AIへのprompt転送と法務本文・公開の最終承認を行う。
- Web実装からの返却はdeployment reference、Web Issue、ユーザー操作参照、公開URLとsource digestを固定し、公開host／route、ログイン不要のHTTP 200、確認済み本文、locale、同一言語内のsupport／privacy／terms相互linkをlive検証する。fixture検証はtool regressionに限定し、App Store証拠にしない。live検証済みの結果だけを申請準備・提出へ引き継ぐ。
- この方針はAppLibraryの編集・移行・デプロイ、DNS変更、App Store提出を単独で認可しない。実操作は対象リポジトリの規則、確定した配置、設定済み個人アカウント／target、Issue contractと必要な承認に従う。既存のoperation allowlistや検証gateは変更しない。

決定の経緯は [D-026](decisions.md#d-026-applibraryのアプリサイトを法務ページの公開先とする) と [D-055](decisions.md#d-055-applibrary法務ページのissue引き継ぎと公開検証を固定する) を参照する。

### 6.2 App Store審査ガイドラインの適用

Appleの[App Store審査ガイドライン](https://developer.apple.com/app-store/review/guidelines/)を、機能の計画時と提出の前の2か所で適用する。正本はAppleのページとし、テンプレートは項目番号、日本語の短い要約、関わる機能の種類、確かめ方を持つ対応表だけを持つ。Appleの本文は写さない。

- 対応表の各項目は、すべてのアプリに関わる`always`、特定の機能を持つときだけ関わる`triggered`、AIが機械的に判断できずユーザーが決める`user-judgment`のどれかとする。
- 計画時は、機能が当たる`triggered`の項目の具体的な要件（例：アカウントを作れるならアプリ内で削除できる、他社のログインを主に使うなら同等の選択肢を出す、デジタルの購入には復元を用意する、ユーザーの投稿には通報とブロックを用意する）を、そのIssueの受け入れ条件へ入れる。当たらなければその旨をIssueに書き、受け入れ条件を変える未決事項は`blocked:user`とする。
- 提出の前は、全項目を`satisfied`、`not-applicable`、`user-confirmed`のどれかにした点検表を`App Store/review/`に置き、対応表の版と点検したbuildのversionに結び付ける。認証を行わない点検toolが成功したときだけ提出へ進む。
- 提出の前にAppleのページの更新日を確かめ、対応表と違えば先にテンプレートの対応表を更新する。取得日から30日を超えたときも確かめ直す。
- 点検表は審査通過の証拠ではない。提出の明示許可、初回の法務承認、release audit、外部操作の権限はこの方針で変えない。

TemplateAppは、対応表と点検toolができたあとに点検し、不足があれば別のIssueで直す。テンプレート自身は提出しないため、点検表をテンプレートにcommitしない。決定の経緯は[D-081](decisions.md#d-081-app-storeの審査ガイドラインを機能の計画時と提出の前の2か所で適用する)を参照する。

## 7. 自動化の範囲

AI は、承認済み仕様を前提として次を止まらず進めます。

1. Issue の分解と依存関係整理
2. GitHub Issue 起票
3. Branch と worktree 作成
4. 実装とテスト
5. Delivery stageとprofileに応じた有界検証と、必要な場合だけの視覚評価
6. `strict`または`release`の反対モデルレビュー
7. 指摘修正と再検証
8. PR 作成
9. Squash Merge
10. Branch と worktree の後片付け

ユーザーへの確認は、仕様を変える判断、認証・課金・公開範囲を変える判断、本番の破壊的操作、法的主張の確定に限定します。

## 8. 対象外

- `Config/ownership.yml`にないアカウントまたは未設定targetで認証済み外部操作を行うこと
- ユーザーの実機をAIの自動完了条件に含めること
- 全アプリへ Supabase、課金、通知、分析、音声を先回り導入すること
- プロジェクト固有の Feature や Core ディレクトリを空のまま量産すること
- 反対モデルが利用できない場合の自己承認
- App Store の法的文面をアプリの実態確認なしで公開すること
