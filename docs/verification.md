# iOS verification

## 1. 目的

AIが「コード上は正しそう」ではなく、Build、Test、操作、見た目を実測したうえでIssueを完了できるようにします。物理端末の最終判断はユーザーが後から行います。

検証コストはDelivery stageと危険度に合わせます。`shape`は動く主要導線、`harden`は一つの品質問題、`release`は完全品質を証明します。高コスト検証を後段へ移しますが、コンパイル、重要ロジック、データ非破壊、秘密非露出は全stageで維持します。

### 1.1 Stage別の境界

検証範囲は`shape`の`iphone-ja`（1条件）、`harden`の`targeted`（非空canonical部分集合）、`release`の`full`（4条件）です。Delivery profileは危険度を決める別軸です。`strict`なshape／hardenは対象安全確認と正式reviewを維持しますが、無関係なrelease matrixは要求しません。

`shape`はBuild、重要Unit Test、主要導線の日本語iPhone Smokeを実行し、Screenshotやvisual reviewなしでcanonical `verify.json`を発行します。理由は`Delivery stage shape passed; not release-ready.`です。`harden`もvisual checkを明示しない限り同じ非visual経路を使います。`release`とvisual checkを持つhardenだけがdraft、Screenshot、visual result、finalizeの二段階経路を使います。

非applicationのdelivery tool／schema／validator／review／evidence変更はworkflow-only経路です。`harden + strict`、application `Verification`／`Verification scope`なし、allowlist内の差分だけを受理します。`Config/ownership.yml`は秘密を含まないaccount／targetの束縛としてallowlistに含まれますが、その変更にもstrictの反対モデルreviewとpre-merge gateが必要です。テンプレートの基準commitの記録`Config/template-base.json`（D-073、D-074）は追加と変更を、Phase記録`Config/releases/<release-id>/phase-records/<record-id>.json`（D-038）は新しいregular fileの追加だけを受理します。Phase記録は追記型なので、既存recordの変更・削除・rename・symlink・実行権限は拒否し、`Config/releases/`配下のほかのpathと、そのほかの未登録の`Config/`配下のpathも拒否します。この二つのpathの変更にも、strictの反対モデルreviewとpre-merge gateが必要です。App Store関連はexact allowlistのlocal guidance、認証を行わないcapture producer、認証を行わないlegal-page handoff producer、認証を行わないread-only source-preparation producerとそのexactなversioned-format guidance／enumerated helpers／直接regression testだけを許可し、実アプリのmetadata内容、採用画像asset、signing、provider実装、App Store／TestFlight operationは拒否します。先にcanonical repository-test evidenceを発行し、次に`.artifacts/issues/${ISSUE}/workflow-evidence-input.json`へschemaVersion 1と非空reasonを書き、`tools/publish-workflow-verify.sh`で`verify.json`を発行します。この経路はXcode、Build、Unit、Simulator matrix、Screenshot、visual evaluationを起動せず、repository evidenceのAC mappingをverifyへ固定します。

workflow-onlyのGit modeはregular fileの追加・削除・同一mode変更だけを原則とします。共有skill追加時だけ、`.claude/skills/<skill-name>`の新規symlinkがexact `../../.agents/skills/<skill-name>`を指し、同じHeadにregular `.agents/skills/<skill-name>/SKILL.md`が存在する場合を許可します。既存symlinkの変更・削除、absolute／escaping target、別名target、target不在は拒否し、worktree上の解決結果だけで承認しません。

`Application-fixture binding:`を持つ`tracked-fixture-v1` Issueはworkflow-onlyではなくapplication経路です。#121と#122を直接Dependenciesへ置き、双方の`state:done`を承認／Claim直前に確認します。`shape / strict / iphone-ja`またはapplication `harden / strict / targeted`に限定し、`visual:` mappingを拒否したうえでsealed nested fixture projectを既存iOS runnerへ渡し、`xcodebuild-stage`でBuild、Unit、case、Simulator cleanupを実測します。bindingの宣言、provider ownership marker、Baseから単調追加されたrepository-test manifest、CLI project、current-Headのcommitted project、final evidenceの`build.project.path`がexact一致しない場合はBuild前または最終検証で拒否します。bindingなしのcontractへfixture allowlistを適用しません。

正式reviewerはsealed contractから決めます。既定はCodex primary→Claude、Claude primary→Codexです。Codex-primary contractがexactly oneの完全な`Opposite-review route: grok-fallback`宣言とユーザー明示承認を持つ場合だけ、exact `cursor-grok-4.6-xhigh`を固定Cursor `ask` launcherで使います。packet、result、receipt、PR renderer、premerge gateはreviewer modelとlauncher bytesを同じIssue／contract／Base／Headへ束縛し、別model、手書き証拠、自己承認を拒否します。

stage未指定のClaim済みcontractは旧release-level gateを維持します。未実行は`deferred / unverified`であり成功ではありません。shape／hardenをrelease readyと報告しません。

[UI Direction Gate](../.agents/skills/ui-direction/SKILL.md)は、現在のユーザーが対象範囲のHTML比較を明示した場合に方向の有無を問わず最優先で適用します。現在の明示省略は、現行性、exact scope、権限、理由、比較指示との非矛盾が明確な場合だけ`explicit-skip` routeとして通常判定を上書きし、曖昧または矛盾する場合は依存UIを`blocked:user`にします。それ以外は、exact hierarchy／flowを覆う確定方向があれば`confirmed-direction reuse`、対象方向が未確定で最初のユーザー向けUI、ルートnavigation／information hierarchyの新設・変更、主要flowの大幅な再設計のいずれかなら`comparison`、方向未確定かつ3 triggerのいずれもなくAcceptance criteriaがhierarchy、navigation、primary-flow interactionを決めない場合だけ`bounded direction-neutral`とします。coverage、triggerまたはneutralityが曖昧ならGateを実行します。Identity bootstrapと純非UIは`not-applicable`で、Gateを評価するのは依存する後続native UIだけです。

比較HTMLは、実装前に情報階層や操作仮説を比較するdecision-support artifactです。revision IDやSHA-256は「ユーザーがどの提示bytesを選択したか」を固定しますが、SwiftUIの動作、Safe Area、Dynamic Type、VoiceOver、keyboard、sheet、navigation、見た目のcanonical evidenceにはなりません。liveな`UI verification`もIssue contract／review packetへ封印されないため、検証・最終reviewは封印済みGoal／Acceptance criteria／Spec anchors／Dependencies、リンク済み確定spec／Decision、current-Head差分と証拠から、有効なroute宣言またはpre-D-030 legacy適用を判断します。Gate後もこの文書のcurrent-Head Build／Test／Simulator経路を省略しません。

宣言候補はAcceptance criterion本文がexact `UI-direction route:` prefixで始まる場合だけです。完全なroute宣言は、候補がexactly oneで、その本文先頭（`AC-*:`の直後）がexact `UI-direction route: <route>; Scope: <nonempty>; Reason: <nonempty>`を満たす場合だけです。`<route>`は`comparison`、`explicit-skip`、`confirmed-direction reuse`、`bounded direction-neutral`、`not-applicable`のいずれかとし、route固有の適用事実はReasonの後へ続けます。prefix外のroute語は候補として数えません。D-030 cutover `2026-09-06T00:31:41Z`より封印済みIssue contractの`fetchedAt`が前で候補がゼロの場合だけpre-D-030 legacyです。routeを推測せず、HTMLやroute宣言を遡及要求せず、contractを変更・再封印せず、元の封印済みAC／spec／Dependencies／current-Head evidenceを検証します。cutover前でも候補が一つ以上あれば通常のroute検証へ進み、malformed、unknown、multipleをrejectします。cutoverと同時刻以降にも同じexactly-one／完全性を要求し、候補ゼロもrejectします。

### 1.2 Phase 5から6への証拠適用

Phase 6 `implementation`は`.artifacts/issues/${ISSUE}/${HEAD_SHA}/evidence-applicability.json`を必須とします。producerはPhase 5のcanonical passed full application `verify.json`、source／target Issue contract、targetと非legacy sourceの`Release-phase binding:`、bindingに封印されたphase-record path／digest参照、現在のGit graphとsource..target diffを検証し、次の入口からschema v1 recordをexclusive publishします。phase-record blob自体はRelease-phase Claim gateで検証済みであり、適用recordはそのsealed参照を保持します。

```bash
tools/evaluate-evidence-applicability.sh \
  --issue "${ISSUE}" \
  --base-sha "${BASE_SHA}" \
  --head-sha "${HEAD_SHA}" \
  --input "${INPUT_JSON}"
```

入力のexact top-level fieldは`schemaVersion`、`sourceVerify`、`sourceContext`、`targetContext`、`impact`、`reason`、`evaluatedAt`です。contextは`artifactDigest`、`configurationDigest`、`sdkDigest`、`signingDigest`、sorted nonempty `scope`を持ちます。impactはsource..target diffの全changed pathをsorted順でexactに覆い、各entryに`path`、`classification`、`scopes`、`dependencies`、`reason`を持たせます。classificationは`unaffected`、`affected`、`unknown`です。dependencyは現在Headのregular Git blobへ`present`とexact digestを記録するか、存在しないpathへ`missing`とnull digestを記録します。

recordはrelease／revision／Phase 5→6／scope、source／target phase-record参照、Phase 5証拠とcontract、Phase 6 Issue／Base／Head／contract、両context、actual diff digest／changed paths、全impact、判定と時刻をcanonical bytesで固定します。判定は次の三つだけです。

- `reuse`: source Headとtarget Head、全contextがexact一致し、差分、unknown、missing dependency、scope拡張がない。
- `targeted-reverify`: Headまたはcontextが変わった、もしくは`affected` pathがある。recordの`impactScope`を判定後に再検証する。
- `expanded-verification`: `unknown`、missing dependency、またはtarget scope拡張がある。現在のtarget scopeまで検証を広げる。

sourceとtargetのcommit objectはどちらもrepositoryで参照可能で、source Base→source Head、target Base→target Headがそれぞれ祖先関係を満たす必要があります。squash merge後のようにsource Headとtarget Headが分岐していても、両objectからactual source..target diffを固定して判定できます。ただしHeadが異なる時点で`reuse`にはならず、少なくとも`targeted-reverify`です。source commit objectが取得できなければ判定せずfail closedにします。

`targeted-reverify`と`expanded-verification`では、Phase 6 targetのpassed `verify.json`がrecordの`evaluatedAt`より後でなければreview／releaseへ進めません。`reuse`では元のPhase 5 full proofをそのまま検証し、Phase 6で再実行したと表現しません。review packet schema v2は`evidenceApplicability`と`evidenceApplicabilityFile`を対で封印し、元証拠と元contractもexact digestで保持します。PR renderer、pre-merge、release/package preflightは同じrecordを再検証し、別candidate、古いreview時刻、atomic replacement、artifact digest不一致を拒否します。

D-049のrelease-phase binding互換cutoff `2026-09-14T00:00:00Z`より前に封印され、`Release-phase binding:`を持たないPhase 5 source contractだけは元bytesのままlegacy sourceとして使用できます。Phase 6 target bindingがrelease、revision、scopeを固定し、recordは`sourceLegacy: true`、`sourceRecord: null`として架空のPhase 5 recordを作りません。sourceのpassed full proofとGit identityは引き続き必須です。cutoff以後のsourceにはPhase 5 `implementation` bindingを要求します。Phase 6 bindingを持たない既存Issueは従来の直接full `verify.json`経路を維持し、適用recordを推測生成しません。

証拠適用は提出操作そのものの証明ではありません。package integrity、bundle identity、current build artifact digest、privacy／legal、公開権限、認証account／target、provider保存後readbackなど提出固有のpreflightは、Phase 6の実行ごとに従来どおり確認します。

### 1.3 Release disposition

D-050 cutover `2026-09-15T11:00:00Z`以後に封印されたPhase 5／6 `implementation` contractは、`.artifacts/issues/${ISSUE}/${HEAD_SHA}/release-disposition.json`を必須とします。`tools/record-release-disposition.sh`はIssue／Base／Head、Issue contract digest、release identifier／revision／phase／scope、Base commitにあるphase-record path／digestを固定し、入力のentriesと停止後判断をcanonical no-replace recordへ発行します。cutover前のcontractはrecord欠落を理由に拒否せず、既存bytesを再封印しません。

recordは次を別々に保持します。

- userが期限付きで明示承認したsafe／lowの`accepted-defect`
- 修正を追跡するがacceptとは扱わない`deferred-defect`
- 意図的に実行しなかった`omitted-test`
- 事実が確認できていない`unverified`
- repository failure／timeout recordへexact path／digestで束縛した`shrink`／`split`／`defer`／`wait`

未実行、省略、未検証、failure、timeoutを`verify.json`や`repository-tests.json`のpassedへ加えません。accepted defectのapprovalが別Issue／Base／Head、期限切れ、またはreview low finding由来なら拒否します。data loss、secret leak、billing、重大なmoney／date-time calculation、primary-flow crash、authentication、privacy、legal、unknownをaccepted defectにできません。deferred defectがcritical／high／unknownまたは同じblocker分類の場合と、execution decisionが`wait`の場合は、review approval、pre-merge、release preflightを通しません。

review packet schema v2は`releaseDisposition`と`releaseDispositionFile`を一緒に持ちます。各descriptor ownerはrecordの自己申告だけでfailure集合を作らず、同じIssue／Headのattempt 1／2を独立して開き、存在するfailure bytesと存在しない候補の両方を処理終了まで保持・再照合します。disposition時刻はcurrent verify、repository tests、evidence applicabilityより前にできず、review時刻はそれらとrelease dispositionの最も遅い時刻より後でなければなりません。PR rendererはapproved low findingsをproduct defect承認と別に数え、accepted／deferred／omitted／unverified／failed-timeoutを各件数とfollow-upで示します。release/package preflightはevidence applicabilityを検証した後も独立してdispositionを再検証します。

## 2. 環境の解決

`tools/resolve-simulator-matrix.sh` はIssueバッチ開始時に一度だけ実行します。

1. 使用するXcodeを確認する。必要な場合は `DEVELOPER_DIR` をコマンド単位で指定する。
2. Xcode versionとbuildを記録する。
3. `Config/dedicated-simulators.json`が宣言する専用deviceのRuntimeを選ぶ。Templateの宣言はiOS 27.0の`iOS-Template iPhone 17 Pro`と`iOS-Template iPad Pro 13-inch (M5)`で、D-063、D-070、D-079に従う。専用の2台を持たないアプリは、Macの共有の2台（iOS 27.0の`Shared iPhone 17 Pro`と`Shared iPad Pro 13-inch (M5)`）を宣言できる。共有の2台はMacの管理者だけが作り、消す（D-098）。
4. iPhone caseには宣言したiPhoneのDevice Typeを使う。最新機種を探し直さない。
5. scopeがiPad caseを含む場合だけ、宣言したiPadのDevice Typeを使う。
6. `full`は4行、`iphone-ja`は日本語iPhoneの1行、`targeted`はIssueで宣言したcanonical部分集合を作る。
7. `.artifacts/batches/${batchId}/simulator-matrix.json` へ保存する。

Claim／Resume後のIssue worktreeから、[ios-verifyのlocked command](../.agents/skills/ios-verify/SKILL.md#application-verification)をそのまま実行します。resolverとrunnerはいずれもそのworktreeの実装を使います。matrix IOはraw `../../.artifacts`、primary直下の`.worktrees`配置、Git metadataの往復参照を照合し、primaryの物理artifact storeを`O_NOFOLLOW`付きdescriptorで開きます。親directoryとmetadataを操作終了まで保持・再照合するため、任意linkや途中の差し替えは拒否します。clean detached test worktreeの物理的なprivate storeも維持します。凍結済みの完全なmatrixの再利用では、そのbyte列を変更しません。

宣言したRuntimeが利用できない場合や、Device Typeがインストールされていない場合は、別端末へ自動フォールバックしません。`blocked:environment`として停止します。

### 2.1 Repository test prerequisites

`tools/tests/test-*.sh` はmacOSのBashと標準コマンド（`cat`、`cp`、`dirname`、`grep`、`mktemp`、`sed`、`tar`、`shasum`など）が使える開発環境を前提とします。追加・開発用コマンドは各entrypoint先頭の`require_test_commands`に宣言し、直接呼ぶものだけでなくfixtureや子toolが使うものも含めます。

| 依存 | 使用範囲・準備 |
| --- | --- |
| `rg`（ripgrep） | foundation、bootstrap、Claim／state／workflow、App Store screenshots／skills、runner回帰等の検索・assertion・fake-gh分岐。PATH上の実行ファイルが必須。未導入なら例として`brew install ripgrep`で導入する |
| `git`、`ruby`、`jq` | repository／contract／JSON／fixture操作。各testが使うものを宣言。Rubyの標準ライブラリを含む。`jq`もPATH上の実行ファイルが必要 |
| `swift`、`swiftc`、`/usr/bin/swiftc`、`/usr/bin/xcrun` | Swift validator、画像／動画inspection、bootstrap、evidence等。Xcodeの開発ツールが利用可能なこと。runner／premergeがabsolute pathで使うコンパイラも個別に確認する |
| `node` | `test-feedback-worker.sh`だけが、アプリ内フィードバックのWorkerのtestを実行する。Node 24以上が必要で、packageは使わない |
| `python3` | app-icon、mediaのfixtureとbootstrap。foundationは`tomllib`を使うためPython 3.11以上が必要。foundationを子として実行するbootstrapも同じ条件を開始前に確認する |
| `${CC:-cc}` | `test-cross-model-review.sh`と`test-review-shared-artifacts.sh`のnative reviewer fixtureコンパイル。`CC`は単一の実行ファイル名またはパスとし、flagsを混ぜない |
| `codex` | `test-cross-model-review.sh`だけが実際のnative Mach-O Codex sandboxを使用。他のtestには一律要求しない。既存のMach-O／sandbox検査も維持する |
| `cursor-agent` | sealed Grok fallbackを実際に実行するときだけ、認証済みCLIとexact `cursor-grok-4.6-xhigh`が必要。repository testはsanitized環境を検査するfixtureを使用し、実accountやnetworkを要求しない |

`tools/tests/lib/prerequisites.sh`はfixture作成・assertion前に外部実行ファイルの有無を確認します。shell alias／関数だけでは満たしません。不足時は`test prerequisite unavailable`、test名、不足コマンドをstderrへ出し、exit 69で停止します。skipや成功ではなく環境不足であり、assertionが製品の不具合を検出した結果とも区別します。Pythonのversion／module不足も同じ扱いです。PATH全体や認証情報は出力しません。

テスト内でmockする`gh`、`claude`、`security`、`xcodebuild`、`xcrun`やprovider接続を、本物のアカウント／認証要件へ置き換えません。上表の実コンパイル／inspectionとは区別します。各testの開始前チェックはコマンド存在確認であり、実行成功やXcode／Simulator／外部サービスの検証を代用しません。

不足環境の回帰は`bash tools/tests/test-prerequisites.sh`で実行します。private PATHを使い、ホストからコマンドを削除せず、実際の入口がfixture作成前に止まることを確認します。依存が揃った状態の正式な全件成功は、引き続き`tools/run-repository-tests.sh`によるcurrent-Head証拠で確認します。

## 3. 固定されるmatrix

```json
{
  "schemaVersion": 2,
  "batchId": "2026-08-21-settings",
  "resolvedAt": "2026-08-21T12:00:00+09:00",
  "xcode": {
    "path": "/Applications/Xcode.app/Contents/Developer",
    "version": "26.5",
    "build": "17F42"
  },
  "runtime": {
    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-27-0",
    "version": "27.0"
  },
  "cases": [
    {"id": "iphone-en", "family": "iPhone", "deviceType": {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro", "name": "iPhone 17 Pro"}, "locale": "en_US", "language": "en"},
    {"id": "iphone-ja", "family": "iPhone", "deviceType": {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro", "name": "iPhone 17 Pro"}, "locale": "ja_JP", "language": "ja"},
    {"id": "ipad-en", "family": "iPad", "deviceType": {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB", "name": "iPad Pro 13-inch (M5)"}, "locale": "en_US", "language": "en"},
    {"id": "ipad-ja", "family": "iPad", "deviceType": {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB", "name": "iPad Pro 13-inch (M5)"}, "locale": "ja_JP", "language": "ja"}
  ]
}
```

この値はschema v2の形式例です。versionとDevice Typeは、専用deviceの宣言とそのバッチで取得した一覧から決まります。schema v2は条件だけを封印し、UDIDやdevice名を持ちません。resolverはmatrix作成時にSimulatorを作成しません。runnerは各caseの直前に専用deviceをleaseし、managerがそのdeviceを停止してeraseします。既存のschema v1はcaseごとの`udid`を持つlegacy matrixとしてbytesを変更せず再検証でき、新規matrixへ変換しません。schema v1のmatrixでは新しい実行を開始できず、runnerはSimulator操作とleaseの前に拒否します。

### 3.1 Simulatorのシステム言語と地域

matrixの`language` / `locale`は、アプリ起動引数とUI Testだけでなく、各caseでleaseした専用Simulatorのシステム設定にも適用します。runnerは封印済みmatrixの`en` / `en_US`から`AppleLanguages = [en-US]`と`AppleLocale = en_US`、`ja` / `ja_JP`から`[ja-JP]`と`ja_JP`を導出します。呼出し元の環境変数や追加引数でこの値を置き換えません。

アプリをインストールする前に、allocation ID・session・exact UDIDとlive identityを照合したBootedデバイスへ設定を書き込み、そのdeviceだけをshutdown／bootしてSpringBoardへ反映します。この再起動では設定を消すeraseを行いません。再起動後と各caseの撮影直前（画像を作らないstageでは操作検査の終了時）にglobal preferencesを読み戻し、言語配列・地域が宣言と完全一致しなければcaseを失敗にします。書込み、再起動、読取りの失敗や不正なplistも成功へ読み替えません。個人用Simulator、別batchのデバイス、Macの言語設定は変更しません。

画像評価ではアプリ本文に加えてステータスバー等のsystem chromeを確認します。特にiPadの日付が英語caseでは英語、日本語caseでは日本語で表示されることを実際の画像から確認し、アプリ起動引数だけをシステム言語の証拠にしません。caseの必要証拠をdevice外へ保存した後にそのdeviceを停止してleaseを返します。次caseは改めてleaseし、eraseした状態から始めます。

### 3.2 Mac共通のSimulator資源管理

runnerはrepository lockを先に取得し、その内側で`tools/lib/ios-simulator-resource.rb`の短時間Mac共通lockを使います。managerはdeviceを作成、clone、rename、削除しません（D-063）。`allocate`は`Config/dedicated-simulators.json`が宣言するexact name、Device Type、Runtimeと一致するdeviceがちょうど1台あることを確認します。0台または2台以上、型やRuntimeの不一致、利用不可なら`blocked:environment`です。そのdeviceが停止中でなければ、lease外で使用中とみなして待ちます。

stable `IOS_TEMPLATE_SIMULATOR_SESSION_ID`はwrapperから子processへ継承します。repository、worktree、Issue、Headが変わっても、同じsessionが2つ目のleaseを持つことはありません。同じ専用deviceの同時leaseも拒否します。Mac全体の4枠へは、専用deviceのlease、旧managerが`state-v1.json`へ記録した有効な割り当て、起動中の管理外`iOS-Template-` deviceを合算して数えます。旧状態fileは数えるために読むだけで、変更しません。反対に、旧toolのままのrepositoryで動く旧managerは、自分の状態fileと起動中の`iOS-Template-` deviceだけを数え、専用leaseと専用deviceを数えません。そのため、専用deviceのlease中にそのrepositoryが割り当てると、Mac全体で4台を超えることがあります。この制約は、各repositoryが新しいmanagerへ移るまで残ります（D-062、D-063）。使用中のdeviceを待つ要求は、Mac共通の`dedicated-queue-v1.json`に来た順の番号、owner、待ち始めの時刻を記録し、deviceが空いたらいちばん前の要求にだけleaseを渡します。待っている間は自分の順番と前にいる数を標準エラーへ出し、ownerまたは待っているprocessが消えた要求は取り除きます。待機の既定は専用deviceで60秒、共有deviceで1800秒で、`--wait-seconds`で変えられ、取消可能です。上限を過ぎた要求は`blocked:environment`で止まり、待ちから外れます。待ちの記録を知らない旧managerは、この順番を飛ばすことがあります（D-098）。既定では対象volumeに8 GiB以上の空きがない場合、leaseを`blocked:environment`で止めます。

lease直後に、managerは専用deviceをeraseし、完了を記録してからrunnerへ返します。eraseに失敗した場合はleaseを返し、成功扱いにしません。`release`はdeviceを停止し、停止を確認してからleaseを返します。停止を観測する前にdeviceが一覧から消えた場合は、`cleanup.status: unverified`、`deviceState: absent`としてleaseを返し、`release`自体は失敗します。この場合は停止の証明にならず、runnerは成功形式の証拠を公開しません。receiptは`schemaVersion: 2`、`kind: dedicated-lease`で、eraseの証明（`preparation`）と停止の証明（`cleanup.deviceState: Shutdown`）を持ちます。通常終了、Test失敗、timeout、INT／TERMでは、exit cleanupがactive leaseだけを返します。SIGKILLやMac再起動で残ったleaseは、次回runner開始時にowner PIDとprocess start identityを照合し、deviceを停止して返します。旧managerのschema v1 receiptと削除証明は変更せず、既存の証拠をそのまま検証できます。

eraseの直後に、managerは専用deviceの背景のserviceをSimSlim（`/opt/homebrew/bin/simslim`、D-107）で合わせます。`allocate --service-profile slim`はAI検証のcase用で、`tools/verify-ios-issue.sh`がこれを渡します。使わない背景のserviceを止め、deviceのメモリはおよそ5分の1になります。`--service-profile stock`と、指定のない`allocate`（App Storeの撮影と録画、`tools/capture-appstore-screenshots.sh`と`tools/record-appstore-preview.sh`）は止めない状態です。`xcrun simctl erase`は止める設定を消さないため、leaseのたびに`simslim on`または`simslim off`で合わせ、deviceを起動して、slimなら`simslim verify`が成功すること、stockなら`simslim status --json`の`verdict`が`stock`であることを確かめ、deviceを停止してからrunnerへ返します。合わせられない、確かめられないときはleaseを返し、`blocked:environment`で止まります。合わせた結果（要求、結果、SimSlimの版）はlease stateのeventへ記録し、receiptの形（`preparation`）は変えません。同じ操作が使用中のleaseをもう一度求めたときは、そのleaseを準備した状態が要求と合う場合だけ返し、合わなければ（たとえばslimで準備したleaseへのstockの要求）`blocked:environment`で止めます。SimSlimのないMacでは、前に止めた設定がeraseの後も残っているかを確かめられません。そのため、slimの要求はSimSlimを呼ばずに`unavailable`と記録してdeviceを渡し、stockの要求（撮影と録画）は`blocked:environment`で止めます。managerがSimSlimで使うのは`version`、`on`、`off`、`verify`、`status`だけです。止めた状態では、StoreKitの購入、通知、Widget、Siri／App Intentsが動かないことがあります。これらをtestするアプリは、残す分類を決めるIssueを先に行います（未対応）。手でdeviceを止めない状態へ戻すには`simslim off <UDID>`を使います。英語、iPad、4条件、派生アプリ、共有の2台での効果は未確認です。

read-only inventoryは次で確認できます。

```bash
ruby tools/lib/ios-simulator-resource.rb inventory
ruby tools/lib/ios-simulator-resource.rb recover --dry-run
```

出力には、専用deviceのlease、owner／allocatorの活動状態、空き容量、eraseと停止の結果が出ます。あわせて、旧managerの有効な割り当て（`legacyAllocations`）、4枠の合計使用数（`capacityInUse`）と上限（`limit`）、active durable recordを持たない`iOS-Template-` device（`protectedUnmanagedDevices`）も出ます。引数なしの`recover`は、このmanagerのleaseのうちownerが消えたものだけを停止して返します。管理外device、手動device、別owner、旧managerの割り当てには触れません。全件削除、`delete unavailable`、名前やShutdown状態だけの手動削除は行いません。

`tools/tests/test-ios-runner-system-locale.sh`は、4条件の値・再起動順序・環境変数の非採用と、言語／地域不一致、欠落・型違い・不正plist、書込み／読取り失敗、再起動後の設定消失、UI操作後の設定変化を検査します。fake Simulatorによる回帰テストは実Simulatorの表示確認とは別の証拠です。

### 3.3 Phase 6のApp Store画像

Phase 6のスクリーンショットは通常の4条件application verificationとは別のdisplay-family成果物です。iPhoneの画像は、App Storeの必須サイズであるDynamic Island (medium display)の1206×2622（family `iphone-6.3`、D-079）で作ります。その装飾・編集は、App Storeのワークスペースが共通スキル`appstore-creative`で行って納品し、アプリは納品物を`appstore-intake`スキルで取り込んで確かめます（D-106）。`ja`と`en-US`を別の面／raw／納品物として扱います。iPadの撮影も`tools/capture-appstore-screenshots.sh`へrouteし、iPhone画像を拡大しません。既存画像の見出し、背景、frame、font、順序だけの変更は再撮影しません。

新規raw撮影は`tools/with-ios-simulator-lock.sh`の内側で`tools/capture-appstore-screenshots.sh`を実行し、同じMac共通resource managerを使用します。撮影はlocale／familyごとにplatformの専用deviceを一台ずつleaseし（lease前にerase、release時にshutdown）、画像とsanitized receiptをdevice外へ保存して停止を確認してから次の条件へ進みます。D-079により専用iPhone 17 ProはiPhoneの必須画像サイズ（1206×2622、family `iphone-6.3`）の機種、専用iPad Pro 13-inch (M5)はiPad 13-inch（2064×2752、family `ipad-13`）の機種なので、撮影画像を合成や切り抜きなしで使い、manifestへは各familyのApple公式の機種名と実際の画像サイズを記録します。宣言と異なるRuntimeやfamilyに対応しない専用deviceでは、Simulatorを変更する前に停止します。Goldieの`capture`は専用deviceを選べないため使わず、撮影結果をGoldieへimportします。失敗、timeout、INT／TERMも同じrelease経路を通し、cleanup失敗は枠とdurable recordを残して成功扱いしません。fake `xcrun`によるrepository testはこの順序とcleanupの回帰であり、実画像品質の証拠ではありません。

描画／capture成功はPhase 5 full proof、`evidence-applicability.json`、visual audit、release-auditor、package seal、App Store account／target preflight、upload、submitの代用ではありません。`reuse`は元のPhase 5証拠が同じcandidate／contextへ適用可能という意味だけで、新たに実行したと報告しません。

## 4. 実行段階

### Fast route: focused Build and Test

`fast`は安定した現在Headで次を実行します。

```bash
tools/verify-fast-issue.sh \
  --issue "$ISSUE" \
  --expected-base "$BASE_SHA" \
  --project ExampleApp.xcodeproj \
  --scheme ExampleApp \
  --test-identifier ExampleAppTests/DomainAcceptanceTests/allAcceptanceCriteria \
  --destination-udid "$IPHONE_UDID"
```

この経路はBuildを1回、指定Unit Testを1回実行し、警告・失敗・Skipがないことを確認して`focused-code`のcanonical `verify.json`を発行します。4条件matrixの解決、アプリ操作、Screenshot、視覚評価は行いません。Issue contractがexplicit `fast`でない場合、またはBase..HeadにUI source、security／service import、migration、ownership、release、delivery gateなどの高リスクpathが含まれる場合は拒否します。

文書だけの変更は、従来どおりXcode自体を起動しないdocumentation-only経路を使用できます。

### Stage A: 静的確認

- 変更ファイルとIssue Scopeの対応
- 追跡対象への秘密混入スキャン
- 日本語の文字列、localization可能な管理、既存翻訳の破壊がないこと。新規英訳の完成確認は仕上げ範囲で行い、延期箇所は記録する
- Compile-time warningの差分
- pre-D-030 legacy以外では、封印済みAcceptance criteria全体でexactly oneの有効なroute宣言があり、一つのAC本文先頭がexact `UI-direction route: <route>; Scope: <nonempty>; Reason: <nonempty>`で開始し、許可済みroute、非空Scope／Reason、Reason後の適用事実を満たすこと。prefix外のroute語を数えず、確定anchorが`Spec anchors`、選択前提がDependenciesにあること。qualifying legacyでは宣言を要求せず、元の封印済みAC／spec／Dependenciesを検証すること
- `comparison`では、scope、artifact path／revision、提示bytesのexact SHA-256、採用・不採用要素、対象screen／state、native adaptation範囲という共通記録が確定仕様と追記型Decisionへmergeされ、Issueのsealed `Spec anchors`から到達できること。単一案はselected concept IDを持ち、hybridは全採用要素からsource concept IDへのexhaustive mappingを持つ。hybridのselected／base concept IDはユーザーがbaseを明示した場合だけ持つこと
- `confirmed-direction reuse`では、route宣言のScope／Reason、Reason後の覆われるhierarchy／flowと、再利用する確定済みUI方向anchorが一致すること
- `bounded direction-neutral`では、対象方向が未確定でも3 triggerのいずれもなく、Acceptance criteriaと実装がhierarchy、navigation、primary-flow interactionを決めないこと。route宣言のScope／ReasonとReason後の非決定境界、関連する確定済みproduct／behavior anchorが一致すること
- 現在の明示的な比較省略では、`explicit-skip`宣言のScope／ReasonとReason後の指示の現行性、権限、比較指示との非矛盾が封印済みAcceptance criterionから裏付けられ、関連する確定済みproduct／spec／Decision anchorが`Spec anchors`にあること
- Identity bootstrapまたは純非UIでは、封印済みGoal／Acceptance criteriaとcurrent-Head差分から非UI scope／理由が裏付けられ、関連する確定済みproduct／spec anchorがある一方、UI方向anchorを要求していないこと。live bodyの`UI verification` exact `Not applicable`形式はClaim前に検証し、最終証拠として代用しないこと。Gateを評価するのは依存する後続native UIであること
- `Application-fixture binding:`候補がある場合は最大一つで、#121と#122を直接Dependenciesへ持ち両方が`state:done`であることをClaim前に確認し、exact six-key canonical JSON、`tracked-fixture-v1`／schema 1、`tools/tests/fixtures/`配下のsafe relative fixture root、fixture内のcommitted `.xcodeproj`、sorted unique tool paths、同一provider namespace、許可stage／profile／scopeと完全なapplication Verificationを満たすこと。`skillRoot/application-fixture.json`がHeadのbinding bytesと改行なしでexact一致し、Base既存fixture／skill／tool／Claude aliasの所有権を後付けしていないこと。Headの`SKILL.md`、全tool、Claude aliasが宣言どおり存在すること。repository-test manifest変更はBaseのschema、head-all設定、既存rule／testをexact保持したsafeなprovider固有追加だけであること。binding外path、live app、root project／workspace、別provider、core workflow／security、delete／rename／gitlink／不正mode／symlinkを拒否すること
- App Icon Issueでは、ユーザーが明示選択したstable concept IDと確定brief、選択済みPNG、default AppIcon entry、`Config/app-icon.json`のprompt summary／generator／dimensions／asset path／exact SHA-256が一致し、`tools/validate-app-icon.sh`が成功すること。候補やpreviewを製品assetまたはcanonical iOS evidenceとして扱わず、この選択でUI Direction Gateを満たしたと推測しないこと
- 3D asset authoringを含むIssueでは、共有`ios-design-3d-asset` routeが使われ、Issue／PR証拠にauthoringの経路（`claude`、`codex`（Codex `gpt-6.1-sol`と`gpt-6.3-astra`）、または`tripo`）と、経路を選んだ理由が記録されていること（D-082）。統合・format validation・RealityKit実装・Build／Test・reviewは一般のClaude／Codex経路で検証してよい

### Stage B: Build and unit tests

- 現在のHead SHAを取得
- current Headと信頼済みBaseのrangeを検証し、filterを起動しないplumbingとdescriptor readでtracked inventory、index flag、mode、bytesがexact Headに一致することを確認する
- Issueが影響するschemeをBuild
- Unit Testを実行
- 失敗、Skip、件数を記録
- worktreeごとのDerivedDataを使用

BuildとUnit Testは同じHead SHAにつき一度実行し、4つのlocaleごとに重複実行しません。

tracked fixture routeではrunner入力の`--project`をsealed bindingへ照合し、fixture root内のcommitted projectがexactly oneであることを確認します。Build前にHead ownership marker／`SKILL.md`／全tool／Claude aliasのmode／bytes／target、Baseでのfixture／skill／tool／alias surfaceとmarkerの関係、Base→Head repository-test manifestのsafeな単調追加を検証します。raw-Head source snapshotとproject subtreeの既存digestをそのまま発行し、final `verify.json`でproject pathを再照合します。applicationの`changeClassification: application-code`と`executionRoute: xcodebuild-stage`を維持し、fixture成功をTemplateApp統合、production provider設定、remote operation、release-readyへ読み替えません。

Issueの受け入れ条件がRepositoryのdelivery tool、guard、workflow、evidence producer自体へ依存する場合は、iOSのUnit Testだけで代用しません。`tools/run-repository-tests.sh` を使い、runner所有のclean detached worktreeでcontractが決めたrepository testsを実行します。成功したtestのexit status、sanitized output digest、時刻、source／runner bytes、AC別mappingを `.artifacts/issues/${ISSUE}/${HEAD_SHA}/repository-tests.json` へno-replaceで保存します。test本文のstdout/stderrはartifactへ保存しません。失敗、Head変更、dirty caller、contract／plan不一致、mapping不足、既存artifact衝突のどれかがあればcanonical evidenceは発行しません。

runnerは、互いに独立したtestを複数のworkerで同時に実行します（#411）。worker数の既定は4で、`IOS_TEMPLATE_REPOSITORY_TEST_JOBS`に1〜8の整数を指定すると変えられます。不正な値はtestを始める前に止まり、1を指定すると従来と同じ順次実行になります。各workerは同じrevisionの自分のclean detached worktreeを持ち、plan順に次のtestを取ります。各testは従来どおり自分のprocess groupと1件の上限時間で動き、timeoutではそのgroupだけを回収します。最初の失敗またはtimeoutの後は新しいtestを始めず、実行中のtestは上限時間内に終わらせ、始めなかったtestを`unexecutedTestPaths`へ記録します。runnerが中断されたときは、実行中のすべてのtestのprocess groupを回収してからworktreeを消します。evidenceはplan順の結果を持ち、各testの時間帯は重なってよいが、suiteまたはrevisionの時間帯の中に収まります。Simulator、Macで共有するlock／state、固定pathなど、ほかのtestと同時に動かせないtestは、本文の先頭10行のどれかをexact `# repository-test-execution: exclusive`とし、ほかのtestが動いていないときだけ一つで実行します。testへは`IOS_TEMPLATE_REPOSITORY_TEST_JOBS`を渡さず、test内で使うrunnerは既定のworker数で動きます。

`tools/publish-workflow-verify.sh`、`tools/publish-documentation-verify.sh`、`tools/visual-review-packet.sh`は、`tools/validate-verify-json.swift`を毎回interpretせず、`tools/lib/swift-tool-cache.sh`がsourceとtoolchainごとに一度だけcompileしたbinaryで実行します。cacheはrepositoryの外のこのuser専用のcache directory（`getconf DARWIN_USER_CACHE_DIR`配下、`IOS_TEMPLATE_SWIFT_TOOL_CACHE`で絶対pathへ変更可）に置き、key（cacheの形式、`DEVELOPER_DIR`、選択中のdeveloper directory、`swift --version`、file名、sourceのbytes）が一致し、binaryのbytesが名前のSHA-256と一致するときだけ使います。壊れた、差し替えられた、書き込み可能なbinaryは消してcompileし直し、このuserの0700のdirectoryでないcacheでは止まります。

#### Repository test planと対象実行

`2026-09-13T13:03:38Z`以後にClaimするworkflow-only `harden + strict` Issueは、一つのAC本文先頭へexact `Repository-test scope: targeted|head-all|base-and-head; Reason: <nonempty>`を置きます。Issue contractは要求scopeと理由だけを封印します。exact test pathは実装後、current Headのproducerがimmutable Base／Head／contract bytes、Headの`Config/repository-tests.json`、sorted Base..Head changed pathsから解決し、`.artifacts/issues/${ISSUE}/${HEAD_SHA}/repository-test-plan.json`へno-replaceで保存します。

- `targeted`: changed pathが解決する既知の単一または複数domainに属するtestのsorted unionを選ぶ。changed testはmanifest上の自身のdomainへ解決する。導入したアプリでApp Storeの準備のtestを流し直す回帰（`tools/tests/test-adopted-app-own-project-preparation.sh`）は、単独で上限を超えるため専用のdomain`adopted-app-preparation-replay`に置き、そのtest自身の変更だけで選ぶ。ほかの変更では選ばず、リリース前の`head-all`で流す（D-108）。
- 未知path: 全件へ昇格せずplan生成を拒否し、manifest coverageまたはIssue scopeを修正する。
- `head-all`: release、nightly相当の明示実行、またはユーザーがIssue contractで明示要求した場合だけHeadの全inventoryを選ぶ。manifest／runner／`tools/tests/`変更から自動選択しない。
- `base-and-head`: baseline／regression比較をACが明示するときだけ、BaseとHeadそれぞれの全inventoryを実行する。

planはIssue／Base／Head／contract digest、要求・解決scopeと理由、manifest digest、changed pathsとdiff digest、sorted exact test paths、全AC順のmappingを持ちます。mappingは各ACをexactly once含み、参照のunionがplanのtest集合と一致しなければ生成しません。schema v3 `repository-tests.json`はplan path/digest、resolved scope、current-Head producer、実行結果を持ち、review packet、result publication、PR本文、pre-merge gateは同じplan bytesをimmutable Git入力から再計算します。開発中の対象testは1件300秒、通常完了の`targeted` suiteはaggregate 900秒を上限とし、canonical runnerは安定した最終候補Headで一度だけ使います。runnerは開始前にscope、ordered tests、test count、child／aggregate上限を表示します。独立した長時間entrypointは専用domainへ分離し、変更されていないbootstrap／workflow全体をtest自身の分類だけで巻き込まない一方、変更されたtest自身と対応producerは必ず同じdomainで選択します。`targeted`でmerge、pre-merge、PR本文、workflow E2E、workflow stateのentrypointが選ばれた場合は、各testの`scoped`シナリオだけを記録し、exact Headの成功経路と対象安全境界を確認します。引数なしの直接実行と`head-all`／`base-and-head`は従来どおり全adversarialシナリオを維持します。

suiteまたはdiagnosticでtestが失敗またはtimeoutした場合だけ、runnerは失敗recordの公開後に、そのtestの標準出力と標準エラーをそれぞれ末尾256 KiBまでに切り詰めて`/tmp/ios-template-repository-tests/${physicalWorktreeName}-${sha256OfPhysicalRoot}/issue-${ISSUE}/${HEAD_SHA}/attempt-${attempt}-output.log`へ残し、そのpathを標準エラーへ出します。保存先の起点は`IOS_TEMPLATE_REPOSITORY_TEST_OUTPUT_ROOT`で別の正規化済みabsolute path（`.`、`..`、重なったslashを含まないもの）へ移せますが、各directoryを作る前に物理pathを確かめ、repositoryかcanonical `.artifacts`と重なる場合は何も作らずに保存しません。各directoryは現在のuid所有、mode `0700`、symlinkなしを確かめ、fileはmode `0600`で排他的に作ります。内容にはfixtureの偽の秘密が含まれうるため、所有者限定のまま扱い、再試行の前に行う選択済み対象testの診断だけに使います。canonical evidence、失敗recordのschema、review packet、PR本文へは含めません。保存に失敗しても、失敗recordの公開と終了状態は変わりません。成功したsuiteとdiagnosticは何も残さず、古いfileはrunnerではなく`/tmp`の定期的な削除に任せます。

[workflow e2e](../tools/tests/test-workflow-e2e.sh)は、隔離したGit remote／fake GitHubでdocumentation-onlyのClaim／Resume、検証公開、review、premerge、merge、cleanup、doneと、無関係なBranch／worktreeの保護を検査します。application経路は別の隔離primaryで実際のClaim toolが生成したcontractのexact bytesを、共有runner fixtureの合成repositoryへ変更せず渡し、`tools/verify-ios-issue.sh`のdraft発行を確認します。同じhelperへapplication Verificationを持たないdocumentation-onlyのClaim contractを渡した場合は、Build前の拒否とfake `xcodebuild`呼出し0件を確認します。このapplication経路はfake Xcode／simctlによるCI実行可能なcontract検査であり、実SimulatorのBuild／Test／画面／visual evidenceではありません。実Simulator検証をCI必須にはせず、canonical native検証は対象application Issueで別途実行します。

iOS runner回帰は、共通の`tools/tests/lib/ios-runner-fixture.sh`と独立した17個のtracked entrypointへ分けています。引数なしの`bash tools/tests/test-ios-runner.sh`はshape／scope／timeout群だけを実行します。`scoped`も同じ群、`stubborn`は従来のTERM無視probe診断です。残る群はallocation、cleanup、startup、baseline、identity、inputs、publication、resources、recovery、recovery-before-rename、recovery-after-rename、recovery-final、locking、finalization、finalization-integrity、system-localeで、`tools/tests/test-ios-runner-<群名>.sh`を実行します。各群は自身のtemporary repository、fake Xcode／Simulator、adapter stateを作り、終了時に自身のscratchだけを回収します。

全runner回帰だけをrelease／明示診断する場合は`bash tools/tests/test-ios-runner.sh all`を使います。このコマンドは各群を900秒上限で順番に実行し、一つでも失敗すれば失敗します。通常のcanonical repository runnerは、共通runner／validator変更ではstage、legacy baseline、対象lifecycle統合を含む`ios-verification` coreだけを選び、cleanup、finalization、identity、input、locking、publication、recovery、resource、startup、locale、visualの各adversarial群は対応するtestを直接変更した場合、明示診断、または`head-all`／`base-and-head`だけで追加します。これにより一つの対象変更から全群へ暗黙昇格せず、単一群の成功を全suiteの成功とも扱いません。正式証拠には引き続き`tools/run-repository-tests.sh`を使い、productionの検証、case、assertion、timeout、証拠公開条件は変更しません。

`tools/tests/test-ios-evidence.sh`はapplication evidence validator全体の広い改ざん・path境界を繰り返すrelease／nightly向けのexhaustive testです。通常の`targeted`変更では、変更対象のrunner／publisher／matrix群と対応する統合testを選び、fixture自体またはこのtestを変更した場合だけexhaustive domainを追加します。`head-all`／`base-and-head`では従来どおり実行し、関連する新しい境界を狭い統合testで検証せず省略する理由には使いません。

```bash
tools/run-repository-tests.sh \
  --issue "${ISSUE}" \
  --expected-base "${BASE_SHA}" \
  --map AC-1=tools/tests/test-provider-ownership.sh \
  --map AC-2=tools/tests/test-provider-preflight.sh
```

`prepare-review-packet.sh` はcanonical evidenceを検証してpacket内の `repositoryTests` へ封印します。plan-required contractでは `repositoryTestsFile` に加えて `repositoryTestPlan` とcanonical `repositoryTestPlanFile` path/digestも必須です。したがってreviewerとpre-merge gateは、iOS smoke testとは別に、immutable差分から選ばれたexact suiteと各ACの対応を評価できます。

#### BaseとHeadの全repository tests

cutover後は一つのAC本文をexact `Repository-test scope: base-and-head; Reason: <nonempty>`で開始する。cutover前に封印済みのexact `Repository-test scope: base-and-head; <nonempty>`宣言はschema v2経路を維持する。runnerと全review consumerはsealed contractの宣言だけから両revision実行を必須と判断し、`--base-map`だけでは切り替えない。

全ACへ`--map AC-N=TEST[,TEST...]`でHeadの実装／回帰testを対応付ける。Baseの結果を引用するACにだけ`--base-map AC-N=TEST[,TEST...]`を追加する。scopeを宣言したACには、BaseとHeadそれぞれ自身の全tracked test pathを対応付ける。Baseにはまだ存在しないHeadの新testを要求しない。Base mappingなしは空配列となり、Baseが新機能を証明したとは記録しない。

```bash
tools/run-repository-tests.sh --issue "${ISSUE}" --expected-base "${BASE_SHA}" \
  --map AC-1=tools/tests/test-feature.sh \
  --map "AC-2=${ALL_HEAD_TEST_PATHS_COMMA_SEPARATED}" \
  --base-map "AC-2=${ALL_BASE_TEST_PATHS_COMMA_SEPARATED}"
```

上はAC-2にscope宣言がある場合の形式例であり、各revisionの実在する全inventoryを使用する。現在HeadのproducerがBase、Headの順で別々のclean detached worktreeを作り、各revisionの全tracked testを実行する。各testの既定900秒、process groupの回収、既存の引数規則は維持し、新形式は900秒超を許可しない。失敗・timeout・不足したmappingなら成功recordを発行しない。対象fixtureの成功は実repository全suiteの成功とは別である。

canonical pathは同じ`repository-tests.json`である。cutover前contractは`schemaVersion: 2`、cutover後plan-required contractは同内容をplanへ束縛した`schemaVersion: 3`、`scope: base-and-head`とし、以下を持つ。

- 共通identity: Issue、Base SHA、Head SHA、exact contract path/digest、開始／完了時刻、`status: passed`。
- `producer`: 実行を統括した現在の`headSha`と、二つのrunner fileのexact Head bytes digestを持つ`files`。Baseに新producerがあるとは仮定しない。
- `revisions`: `base`、`head`のexact順序で`role`、`testedSha`、全`suite`／`tests`、開始／完了時刻を記録する。各testは`path`、そのrevisionの`sourceDigest`、`arguments`、完全な`command`、`status`、`exitStatus`、sanitized `outputDigest`、`timeoutSeconds`、`elapsedSeconds`、開始／完了時刻を持つ。
- `acceptanceEvidence`: 全AC順の`id`、`status`、`baseTests`、`headTests`。scope宣言ACは両側の全inventoryに一致し、他ACのBase mappingは省略できる。

validatorはrecordの自己申告ではなく、callerが信頼済みBase／Headのimmutable Git objectから独立に取得した全inventoryとsource／producer digestへ照合する。plan-required経路ではplanも同じGit入力から再計算する。packetは値`repositoryTests`、canonical recordの`repositoryTestsFile`、planの値と`repositoryTestPlanFile`を封印する。record／planがないとpacketを作れず、packet-only検証、result検証、publication、PR本文、premergeでも同じclosureを要求する。古いschema v1／v2 recordとそれを含むpacketのbytesは変更しない。

### Stage C: UI and acceptance matrix

contractで指定されたexact 1条件／targeted部分集合／4条件それぞれで次を行います。

1. Simulatorを対象RuntimeとDevice Typeで準備する。
2. LocaleとLanguageを明示してアプリを起動する。
3. Issueの受け入れ操作を実行する。
4. 期待するUI要素と状態を機械判定する。
5. visual checkを要求する場合だけ主要状態のスクリーンショットを保存する。
6. crash、freeze、操作不能を確認し、要求stageの範囲だけを判定する。

shapeは`testIdentifier`による主要導線Smokeを必須とし、単なるlaunch assertionだけでは完了しません。`fast`と純粋な文書変更はSimulator検証を`not-applicable`とします。

`testIdentifier` caseの任意の`relaunchArguments`は、UI Test成功後、Screenshot前の再起動にだけlocale引数の後から順に付けます。宣言のないcaseは従来の起動と証拠のままです。秘密を含む値はcontractで拒否します。アプリ側のtest hookは`#if DEBUG`等でRelease buildから除外することを推奨します。

UI Direction Gateを通したshapeでは、HTMLのDOMやCSSではなく、確定仕様に採用した情報階層、主要task、navigation、代表stateをnative画面とSmoke Testで確認します。HTMLを開けること、HTML screenshotが似ていること、digestが一致することだけではcase成功にしません。

### Stage D: AI visual evaluation（visual-requiredのみ）

AIはスクリーンショットごとに次を評価します。

- 受け入れ条件との一致
- 切れ、重なり、意図しない余白
- iPhoneとiPadの情報階層
- 日本語と英語の文字量差
- Dynamic Typeとタップ領域への明白な問題
- Sheet、alert、keyboard、orientationなど対象状態
- 参照デザインがある場合の差異。UI Direction Gate由来の場合は確定仕様に採用した階層・導線・状態を比較し、CSS pixel一致は要求しない

releaseでは主開発モデルが一次評価し、反対モデルレビューへ画像を含めます。visual checkを明示したhardenは対象画像だけを評価します。shapeではこの段階を実行しません。

すべての必須画像は確認しますが、評価する完成度はIssueのACと開発段階に合わせます。通常機能で延期を明示した英訳・iPad最適化を、画像があるという理由だけで完成必須にしません。仕上げ・リリースでは日英・端末間の完成度を確認し、延期を残したままfull対応済みとは判定しません。

### Stage D.1: 二段階の証拠公開

visual-required application検証は実行と視覚承認を分けます。非visualのshape／hardenは同じrunnerがBuild、Unit、mechanical caseを完了後、`executionRoute: xcodebuild-stage`、`visualEvaluation.status: not-applicable`のfinal evidenceを直接atomic publishします。visual-requiredのharden／releaseだけがScreenshotとdraftを公開し、visual承認後にfinalizeします。
visual-requiredの`relaunchArguments`は宣言caseにだけdraft、final、visual packetへ同じ配列を記録し、sealed contract digestとvisual packetへ束縛します。nonvisual evidenceには記録しません。
historical evidence表記の`tests:TemplateAppTests/NotificationSettingsTests`はbootstrapのlive identity anchorとしてだけ保持します。Task 4 contractの`acceptanceMappings.checks`ではこの表記を許可せず、`stage:unit-tests`と実行済みcase referenceを使います。

```bash
tools/verify-ios-issue.sh \
  --issue 42 \
  --expected-base "${BASE_SHA}" \
  --issue-contract .artifacts/issues/42/issue-contract.json \
  --matrix .artifacts/batches/settings-2026-08-21/simulator-matrix.json \
  --project ExampleApp.xcodeproj \
  --scheme ExampleApp
```

runnerは `/tmp/ios-template-verify/${physicalWorktreeName}-${sha256OfPhysicalRoot}/issue-42/${headSha}/Attempts/attempt-${uuid}/` の `DerivedData`、`Build.xcresult`、`Tests.xcresult`、`Cases/${caseId}.xcresult`、一時Screenshotだけを使い、Repository内へDerivedDataやresult bundleを作りません。`/tmp` の各directoryは現在のuid所有、mode `0700`、symlinkなしをdescriptor-boundに確認します。成功時はcanonical draft／stage finalの公開完了後、失敗時は`.artifacts/issues/<issue>/<head>/failures/failure-*.json`の記録後に、Issue/Head lockを保持したままsealed configのidentityとdigestを再照合して当該attemptを削除します。所有directoryをdescriptor-boundに再確認して`0700`へ戻し、再帰unlinkと各directory fsyncを完了してからlockを解放します。lock取得前に作成されたlock loserのprivate attemptもdescriptor-boundに回収します。Issue/Head単位のkernel advisory lockはrunner lifetime中だけ保持され、正常終了、signal、crashでkernelが解放します。

起動時はIssue/Head lock取得後、Build前に同じ`${physicalWorktreeName}-${sha256OfPhysicalRoot}`だけを走査します。`issue-*/<40hex>/Attempts/attempt-<uuid>`のうち、各Headの`.verify.lock`を`LOCK_EX|LOCK_NB`で保持できる場合だけ孤児を回収します（現在Headは取得済みlockを使用）。`O_NOFOLLOW|O_DIRECTORY`で開き、自uid所有、`fstatat`と`fstat`のdev/ino一致、内部のmode `0400`のsealed runner configとexact `attemptRoot`／worktree identityを確認します。symlink、別uid、config欠落・不正、識別不能、活動中のHeadはskipし、個別回収失敗も実行を失敗させずstderrへ件数だけを出します。名前や経過時間だけでは削除しません。

`.verify.lock` fileと空のHead／Issue／worktree／Attempts directoryは残します。lock fileをunlinkすると、既にopen済みの別runnerと新規runnerが別inodeをlockするsplit-lockを招くためです。別repository／別worktree ID、ユーザーfile、canonical `.artifacts`とfailure artifactは回収対象外です。failure保持期間とDerivedData配置は変更しません。finalizeとpublication recoveryは公開済みdraft・Screenshot・journalを使い、削除済みattemptのxcresult／DerivedDataを再読しません。

Build、Unit Test、UI caseのいずれかが失敗した場合だけ、runnerはattemptを削除する前に、失敗したstageのresult bundleとlogを同じHeadの`Retained/failure-${uuid}/`へ移します。Buildは`Build.xcresult`と`build.log`、Unit Testは`Tests.xcresult`と`tests.log`、UI caseは`Cases/${caseId}.xcresult`と`${caseId}-ui-test.log`です。`${uuid}`は、同じ失敗の`failures/failure-${uuid}.json`と同じUUIDです。保持領域はrepositoryとcanonical `.artifacts`の外にあり、現在のuid所有、mode `0700`、symlinkなしをdescriptor-boundに確認します。中身は、移したitemと`retained.json`（failure UUID、stage、item、repository root、workspace root、時刻）だけです。DerivedDataとそれ以外のattemptの内容は従来どおり削除し、成功した実行と、この3つ以外のstageの失敗は何も保持しません。保持に失敗しても、attemptの削除は止めません。

保持の上限は、同じworktreeの同じIssue／Headごとに直近1件です。次の実行の開始時の孤児回収が、現在Headと`.verify.lock`を保持できる各Headの`Retained/`で、所有と`retained.json`の照合を通るもののうち最新の1件だけを残し、古いものを回収します。識別できない名前、symlink、別workspace・別repositoryの記録は回収しません。保持分は、失敗後の再試行の前に行う選択済み対象testの診断で、人やagentが原因を確かめるためだけの非公開の材料です。canonical evidence、review packet、PR本文へは含めず、failure recordのexact sanitized schemaも変えません。

production entrypointはprivileged modeのabsolute `/bin/bash -p` で起動し、entrypoint directoryはshell parameter expansion、`builtin cd`、absolute `/bin/pwd`だけで解決します。その後はabsolute `/usr/bin/git`、`/usr/bin/xcode-select`、`/usr/bin/xcrun` を使います。Gitは全呼び出しでRepository localのfsmonitorを無効化し、hooks pathを`/dev/null`へ固定します。`/Applications/Xcode.app/Contents/Developer` が有効なら優先し、それ以外はtrusted `xcode-select -p` のphysical pathを使います。そこからnon-symlinkの `usr/bin/xcodebuild` と同じDeveloper directory内へ解決されるSwift toolchainを固定し、`xcodebuild -version` が成功した場合だけ採用します。Git、Ruby、Swift、XcodeBuild、xcrunはvalidated HOME/TMPDIR/user/localeと固定PATHだけを入れた`env -i`から実行します。Xcode commandだけへ同じcommand-scoped `DEVELOPER_DIR` を追加し、Git、Ruby/Gem/Bundler、DYLD、Swift driver、SDK/toolchain、compiler/build-setting環境を継承しません。callerの `PATH`、`BASH_ENV`、export済みshell function、環境変数でproduction executableを差し替えるinterfaceは持ちません。

`--project` はRepository-relativeなcommitted `.xcodeproj` directoryだけを許可します。runnerはtrusted Gitの`ls-tree` exact inventoryと各object IDへの`cat-file blob`だけからprivate `Source`をdescriptor-relatively構築します。regular blobは実行bitを保存し、mode `120000` はUTF-8のrelative targetがsnapshot内のcommitted file/directoryへ解決される場合だけexact symlinkとしてmaterializeします。absolute/escaping/missing target、ancestor loop、symlink chain cycleはBuild前に拒否し、snapshot全体をseal/fsyncします。Xcodeはmutable worktreeではなくこのraw-Head snapshotだけを物理cwdとしてBuild/unit/UI Testします。worktree側は`git status`やcheckoutを使わず、index inventory、assume-unchanged/skip-worktree flag、tracked mode/bytesをdescriptor-boundでHeadへ照合します。ignored/untracked fileやconversion filterはBuild入力になりません。source digestはversion label、Head、project-relative path、full Head tuple/blobをlength-prefixし、`build.sourceTree.projectPath`は`build.project.path`とexact一致させます。project subtree digestは`build.project`としてdraft/finalへ固定します。Buildはsingle destination、`-parallel-testing-enabled NO`の`build-for-testing`を1回だけ実行します。その後、contractのexact `unitTestIdentifier`を同じdestinationで`test-without-building -only-testing:`し、各`testIdentifier` caseも同じbuildを使います。Build、unit test、caseのdiagnostics/test countsはhuman-readable logをgrepせず、trusted `xcrun xcresulttool` schema `0.1.0` の`devicesAndConfigurations`とtest treeから判定します。Build/unit test/caseのwarning、analyzer warning、errorはすべて0でなければ失敗します。unit stageと各UI stageはsummary、configuration、test treeのすべてで指定した1件だけがexpected target/class/method、exact matrix UDIDとconfigurationでpassedし、failed/skipped/expected failureが0でなければ失敗します。UI caseではcontractのlocale/language引数もcommandに固定します。

Build productはlocked attempt内のDerivedData `Build/Products` 配下にあるregular app directoryだけを候補にし、Bundle IDとBundle executableを検証します。runnerはbundle tree全体をdescriptor-boundに再帰走査し、symlink、special file、別uid、複数hardlinkを拒否してprivate `StagedApp`へcopy、seal、fsyncします。tree digestはrecord type、path、content length/contentをlength-prefixして構造とbytesを一意に固定します。各install直前にstaged tree、Bundle ID、executableを再読してdigest一致を要求するため、Build productやstaged pathの置換をinstallへ持ち込めません。

sealed configはbatch ID、matrix schema、Runtime identifier/version、要求scopeの1case／targeted部分集合／4case、Device Type identifier/nameを固定します。schema v2ではUDIDとdevice名をconfigへ固定せず、最初のBuild直前に1件目のcaseの専用deviceをleaseしてBuildとUnit Testへ使い、そのまま1件目のUI caseへ渡します。以後は前caseのreleaseで停止を確認した後にだけ次caseをleaseします。対象は`Config/dedicated-simulators.json`が宣言する専用deviceだけで、Mac共通stateへrepository identity、Issue、Head、batch、attempt、session、owner／allocator process identity、Runtime、Device Type、exact UDIDを記録します。schema v1の固定UDID matrixは既存証拠の検証、中断した公開の回復、finalizationにだけ使います。runnerは新しい実行をSimulator操作の前に拒否し（D-063）、matrixのbytesや意味は変えません。

各case直前にlive Git Head、tracked Head inventory/bytes/flags、sealed config、canonical contract/matrix、source/project digestとactive allocationのlive identityを再検証します。その後allocationのexact UDIDをbootし、bootstatus、install、exact language/localeでlaunch、bounded liveness、contractの機械checkを直列実行します。visual-requiredのcaseだけScreenshotを取得します。`testIdentifier`はunique case xcresultを使うexact `-only-testing`です。shapeでは主要導線のSmoke Testを必須とし、`launch-succeeded`だけでは代用しません。

case成功はexact UI結果、locale relaunch、process identity/liveness、visual-requiredならdecodable PNGを確認し、対象Bundle IDだけをterminateします。その後、leaseした専用deviceの停止を観測し、終了時空き容量を記録して、sanitized allocation receiptをbatch artifactへno-replace保存してから成功を確定します。deviceは削除しません。通常failure／TERMは記録したactive caseだけを回収します。cleanup失敗は元のTest結果と分けてfailureへ記録し、枠を保持したまま成功形式の証拠を公開しません。正式証拠へpartial attemptをmergeしません。

visual-required成功時はScreenshotとcanonical `verify-draft.json`を一つのno-replace transactionで公開します。非visual shape／hardenはdraftを作らず、mechanical case、Build、Test、`not release-ready`理由を持つcanonical `verify.json`を検証後にatomic publishします。どちらもcontract順序とcurrent Headをpublication直前に再検証します。以下のdraft schema例はvisual-required release用です。

```json
{
  "schemaVersion": 1,
  "status": "awaiting-visual-review",
  "issue": 42,
  "baseSha": "fedcba9876543210fedcba9876543210fedcba98",
  "headSha": "0123456789abcdef0123456789abcdef01234567",
  "issueContract": {"path": ".artifacts/issues/42/issue-contract.json", "digest": "sha256:83346f064f2e8c2df561bc36b3440384621145b2189a5c6dc38966a100da2f6e"},
  "matrixFile": ".artifacts/batches/settings-2026-08-21/simulator-matrix.json",
  "matrixDigest": "sha256:490d32bf9174b57fb9b05a00e0231d22082e4a9576b0377f0df2641d96349d0b",
  "simulatorAllocations": [
    {"caseId": "iphone-en", "path": ".artifacts/batches/settings-2026-08-21/allocation-iphone-en-11111111-1111-1111-1111-111111111111.json", "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111", "allocationId": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "udid": "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"},
    {"caseId": "iphone-ja", "path": ".artifacts/batches/settings-2026-08-21/allocation-iphone-ja-22222222-2222-2222-2222-222222222222.json", "digest": "sha256:2222222222222222222222222222222222222222222222222222222222222222", "allocationId": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb", "udid": "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"},
    {"caseId": "ipad-en", "path": ".artifacts/batches/settings-2026-08-21/allocation-ipad-en-33333333-3333-3333-3333-333333333333.json", "digest": "sha256:3333333333333333333333333333333333333333333333333333333333333333", "allocationId": "cccccccc-cccc-4ccc-8ccc-cccccccccccc", "udid": "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"},
    {"caseId": "ipad-ja", "path": ".artifacts/batches/settings-2026-08-21/allocation-ipad-ja-44444444-4444-4444-4444-444444444444.json", "digest": "sha256:4444444444444444444444444444444444444444444444444444444444444444", "allocationId": "dddddddd-dddd-4ddd-8ddd-dddddddddddd", "udid": "DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"}
  ],
  "executionRoute": "xcodebuild-simctl",
  "xcode": {"path": "/Applications/Xcode.app/Contents/Developer", "version": "26.5", "build": "17F42"},
  "build": {"status": "passed", "scheme": "ExampleApp", "warningsAdded": 0, "project": {"path": "ExampleApp.xcodeproj", "digest": "sha256:c508ebb4550e3fc36666de55b2f9750e95adcbaab20421810f48d7e39b69e15e"}, "sourceTree": {"headSha": "0123456789abcdef0123456789abcdef01234567", "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "projectPath": "ExampleApp.xcodeproj"}},
  "tests": {"status": "passed", "passed": 1, "failed": 0, "skipped": 0},
  "cases": [
    {"id": "iphone-en", "status": "passed", "screenshot": "iphone-en/screenshot.png", "screenshotDigest": "sha256:54808a3902e22d616104502c99f728a3b9fb8f7d00412c2d725a03580e98b6e9", "mechanicalCheck": "test:ExampleAppUITests/SmokeTests/testLaunch"},
    {"id": "iphone-ja", "status": "passed", "screenshot": "iphone-ja/screenshot.png", "screenshotDigest": "sha256:fd1a5bba126762a8aee2cbfd9816ba4983c335bad13cc170e6db5940449bb4b3", "mechanicalCheck": "assertion:launch-succeeded"},
    {"id": "ipad-en", "status": "passed", "screenshot": "ipad-en/screenshot.png", "screenshotDigest": "sha256:8f5674ac5c3bdfa4bc63bf120ee8d6a7706598557fc99b51d37de343e7091e9d", "mechanicalCheck": "test:ExampleAppUITests/SmokeTests/testLaunch"},
    {"id": "ipad-ja", "status": "passed", "screenshot": "ipad-ja/screenshot.png", "screenshotDigest": "sha256:5d173426722d981121aee0251e7c64a2b25797ea3fc154c06c4aaeb433e2ee62", "mechanicalCheck": "assertion:launch-succeeded"}
  ],
  "acceptanceEvidence": [
    {"id": "AC-1", "evidence": ["stage:build", "stage:unit-tests", "case:iphone-en", "case:iphone-ja"]},
    {"id": "AC-2", "evidence": ["case:ipad-en", "case:ipad-ja"]}
  ],
  "workspaceArtifacts": {
    "derivedDataPath": "/tmp/ios-template-verify/worktree-name-64hex-root-digest/issue-42/0123456789abcdef0123456789abcdef01234567/Attempts/attempt-uuid/DerivedData",
    "buildResultBundlePath": "/tmp/ios-template-verify/worktree-name-64hex-root-digest/issue-42/0123456789abcdef0123456789abcdef01234567/Attempts/attempt-uuid/Build.xcresult",
    "testResultBundlePath": "/tmp/ios-template-verify/worktree-name-64hex-root-digest/issue-42/0123456789abcdef0123456789abcdef01234567/Attempts/attempt-uuid/Tests.xcresult"
  },
  "executionCompletedAt": "2026-08-21T12:55:00+09:00"
}
```

Task 5のAI評価はcanonical `.artifacts/issues/42/${headSha}/visual-result.json` を次のexact schemaで書きます。`draft` と `visualPacket` は同じIssue/Headのcanonical pathとexact bytesを固定します。要求scopeの全caseの `images` はpacketのprimary/additional imageを同じ順序、state、path、digestで列挙し、承認時はtop-level、各case、各imageの `findings` が空です。

```json
{
  "schemaVersion": 1,
  "status": "approved",
  "issue": 42,
  "headSha": "0123456789abcdef0123456789abcdef01234567",
  "draft": {"path": ".artifacts/issues/42/0123456789abcdef0123456789abcdef01234567/verify-draft.json", "digest": "sha256:4ae755fb899a15125dfe7db017761abe901e1de00bf266894157826c827a3f2f"},
  "visualPacket": {"path": ".artifacts/issues/42/0123456789abcdef0123456789abcdef01234567/visual-packet.json", "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
  "cases": [
    {"id": "iphone-en", "status": "approved", "images": [{"state": "primary", "path": "iphone-en/screenshot.png", "digest": "sha256:54808a3902e22d616104502c99f728a3b9fb8f7d00412c2d725a03580e98b6e9", "findings": []}, {"state": "settings-open", "path": "iphone-en/settings-open.png", "digest": "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "findings": []}], "findings": []},
    {"id": "iphone-ja", "status": "approved", "images": [{"state": "primary", "path": "iphone-ja/screenshot.png", "digest": "sha256:fd1a5bba126762a8aee2cbfd9816ba4983c335bad13cc170e6db5940449bb4b3", "findings": []}], "findings": []},
    {"id": "ipad-en", "status": "approved", "images": [{"state": "primary", "path": "ipad-en/screenshot.png", "digest": "sha256:8f5674ac5c3bdfa4bc63bf120ee8d6a7706598557fc99b51d37de343e7091e9d", "findings": []}], "findings": []},
    {"id": "ipad-ja", "status": "approved", "images": [{"state": "primary", "path": "ipad-ja/screenshot.png", "digest": "sha256:5d173426722d981121aee0251e7c64a2b25797ea3fc154c06c4aaeb433e2ee62", "findings": []}], "findings": []}
  ],
  "findings": [],
  "reviewedAt": "2026-08-21T13:00:00+09:00"
}
```

次のfinalize commandはcurrent Headとtracked Head bytes/flags、descriptor-bound canonical path、draft/packet digest、Issue、matrix、4case、全reviewed imageのpath/digest/current bytes、承認状態、時刻順序、各mechanical checkとAC mappingのcurrent canonical contract一致を再検証します。Swift finalizerがstrict Task 3 schemaのprivate sealed candidateを完成させ、同じprocess内のvalidatorがexact Base/Issue/Headで検証します。validated candidate FD/inode/digestとinitial canonical `visual-result.json` exact bytes/digestを保持し、canonical rename直前のpublication callbackでもshared draft validator、visual packet validator、canonical visual-result validator、final `visualEvaluation` validatorをdescriptor-boundで再実行します。Git/config/project/source、packet exact bytes、canonical visual-result exact bytes/approval、全PNG bytes/setのいずれかがinitial validation後に変化した場合は公開しません。これらを再検証したまま`renameatx_np(RENAME_EXCL)`でcanonical `verify.json`をatomic no-replace公開して再照合し、fileとdirectoryをfsyncします。standalone `--candidate-file` publicationは許可しません。rename直後のprocess deathから再実行した場合は、既存`verify.json`がowned sealed regular fileでcandidateとexact digest一致するときだけidempotent successとしてfsyncし、mismatched/corrupt/unsafeな既存fileは拒否して保持します。その他の衝突時も既存winnerを保持し、失敗時にpartial `verify.json` を露出しません。

```bash
tools/verify-ios-issue.sh --finalize \
  --issue 42 \
  --expected-base "${BASE_SHA}" \
  --draft ".artifacts/issues/42/${HEAD_SHA}/verify-draft.json" \
  --visual-result ".artifacts/issues/42/${HEAD_SHA}/visual-result.json"
```

Issue/current Head identityを確立した後のrange、tracked Head不一致、その他preflightを含む各失敗は既存結果を上書きせず、`.artifacts/issues/42/${headSha}/failures/failure-${uuid}.json` へ次のexact sanitized schemaでdescriptor-boundなprivate candidateからatomic no-replace publishし、fileとdirectoryをfsyncします。failure writerはGit top-levelとcurrent Headを独立再検証しますが、失敗理由になったtracked状態やBase ancestryを成功条件にはしません。`stage` と `error` はrunnerが定める非秘密の分類だけで、command output、Token、個人pathは保存しません。

```json
{
  "schemaVersion": 1,
  "status": "failed",
  "issue": 42,
  "baseSha": "fedcba9876543210fedcba9876543210fedcba98",
  "headSha": "0123456789abcdef0123456789abcdef01234567",
  "stage": "unit-tests",
  "error": "unit tests failed, were skipped, or reported invalid counts",
  "recordedAt": "2026-08-21T12:50:00+09:00"
}
```

### Stage E: Evidence

`.artifacts/issues/${issueNumber}/${headSha}/verify.json` を生成します。

```json
{
  "schemaVersion": 1,
  "status": "passed",
  "changeClassification": "application-code",
  "reason": null,
  "issue": 42,
  "baseSha": "fedcba9876543210fedcba9876543210fedcba98",
  "headSha": "0123456789abcdef0123456789abcdef01234567",
  "issueContract": {
    "path": ".artifacts/issues/42/issue-contract.json",
    "digest": "sha256:83346f064f2e8c2df561bc36b3440384621145b2189a5c6dc38966a100da2f6e"
  },
  "matrixFile": ".artifacts/batches/2026-08-21-settings/simulator-matrix.json",
  "matrixDigest": "sha256:490d32bf9174b57fb9b05a00e0231d22082e4a9576b0377f0df2641d96349d0b",
  "simulatorAllocations": [
    {"caseId": "iphone-en", "path": ".artifacts/batches/2026-08-21-settings/allocation-iphone-en-11111111-1111-1111-1111-111111111111.json", "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111", "allocationId": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "udid": "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"},
    {"caseId": "iphone-ja", "path": ".artifacts/batches/2026-08-21-settings/allocation-iphone-ja-22222222-2222-2222-2222-222222222222.json", "digest": "sha256:2222222222222222222222222222222222222222222222222222222222222222", "allocationId": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb", "udid": "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"},
    {"caseId": "ipad-en", "path": ".artifacts/batches/2026-08-21-settings/allocation-ipad-en-33333333-3333-3333-3333-333333333333.json", "digest": "sha256:3333333333333333333333333333333333333333333333333333333333333333", "allocationId": "cccccccc-cccc-4ccc-8ccc-cccccccccccc", "udid": "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"},
    {"caseId": "ipad-ja", "path": ".artifacts/batches/2026-08-21-settings/allocation-ipad-ja-44444444-4444-4444-4444-444444444444.json", "digest": "sha256:4444444444444444444444444444444444444444444444444444444444444444", "allocationId": "dddddddd-dddd-4ddd-8ddd-dddddddddddd", "udid": "DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD", "attemptId": "attempt-11111111-1111-1111-1111-111111111111", "sessionId": "session-example"}
  ],
  "executionRoute": "xcodebuild-simctl",
  "xcode": {
    "path": "/Applications/Xcode.app/Contents/Developer",
    "version": "26.5",
    "build": "17F42"
  },
  "build": {"status": "passed", "scheme": "TemplateApp", "warningsAdded": 0, "project": {"path": "ExampleApp.xcodeproj", "digest": "sha256:c508ebb4550e3fc36666de55b2f9750e95adcbaab20421810f48d7e39b69e15e"}, "sourceTree": {"headSha": "0123456789abcdef0123456789abcdef01234567", "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "projectPath": "ExampleApp.xcodeproj"}},
  "tests": {"status": "passed", "passed": 1, "failed": 0, "skipped": 0},
  "cases": [
    {"id": "iphone-en", "status": "passed", "screenshot": "iphone-en/screenshot.png", "screenshotDigest": "sha256:54808a3902e22d616104502c99f728a3b9fb8f7d00412c2d725a03580e98b6e9"},
    {"id": "iphone-ja", "status": "passed", "screenshot": "iphone-ja/screenshot.png", "screenshotDigest": "sha256:fd1a5bba126762a8aee2cbfd9816ba4983c335bad13cc170e6db5940449bb4b3"},
    {"id": "ipad-en", "status": "passed", "screenshot": "ipad-en/screenshot.png", "screenshotDigest": "sha256:8f5674ac5c3bdfa4bc63bf120ee8d6a7706598557fc99b51d37de343e7091e9d"},
    {"id": "ipad-ja", "status": "passed", "screenshot": "ipad-ja/screenshot.png", "screenshotDigest": "sha256:5d173426722d981121aee0251e7c64a2b25797ea3fc154c06c4aaeb433e2ee62"}
  ],
  "visualEvaluation": {
    "status": "passed",
    "packet": {"path": ".artifacts/issues/42/0123456789abcdef0123456789abcdef01234567/visual-packet.json", "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},
    "cases": [
      {"id": "iphone-en", "images": [{"state": "primary", "path": "iphone-en/screenshot.png", "digest": "sha256:54808a3902e22d616104502c99f728a3b9fb8f7d00412c2d725a03580e98b6e9", "status": "passed", "findings": []}, {"state": "settings-open", "path": "iphone-en/settings-open.png", "digest": "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "status": "passed", "findings": []}]},
      {"id": "iphone-ja", "images": [{"state": "primary", "path": "iphone-ja/screenshot.png", "digest": "sha256:fd1a5bba126762a8aee2cbfd9816ba4983c335bad13cc170e6db5940449bb4b3", "status": "passed", "findings": []}]},
      {"id": "ipad-en", "images": [{"state": "primary", "path": "ipad-en/screenshot.png", "digest": "sha256:8f5674ac5c3bdfa4bc63bf120ee8d6a7706598557fc99b51d37de343e7091e9d", "status": "passed", "findings": []}]},
      {"id": "ipad-ja", "images": [{"state": "primary", "path": "ipad-ja/screenshot.png", "digest": "sha256:5d173426722d981121aee0251e7c64a2b25797ea3fc154c06c4aaeb433e2ee62", "status": "passed", "findings": []}]}
    ],
    "findings": []
  },
  "acceptanceEvidence": [
    {
      "id": "AC-1",
      "status": "passed",
      "evidence": ["stage:build", "stage:unit-tests", "case:iphone-en", "case:iphone-ja"]
    },
    {
      "id": "AC-2",
      "status": "passed",
      "evidence": ["case:ipad-en", "case:ipad-ja", "visual:iphone-en", "visual:iphone-ja", "visual:ipad-en", "visual:ipad-ja"]
    }
  ],
  "completedAt": "2026-08-21T13:00:00+09:00"
}
```

`schemaVersion: 1` のapplication変更で必須となるfieldは、上の例にある `status`、`changeClassification`、`reason`、IssueとSHA、Issue contract path/digest、matrix path/digest、execution route、Xcode、Build、Tests、cases、visual evaluation、acceptance evidence、completed timeです。matrix schema v2では`simulatorAllocations`も必須で、matrixと同じcase順にallocation artifactのpath/digest、allocation ID、実行UDID、attempt、sessionを持ちます。validatorは各receiptのexact bytes、Issue／Head／batch、Runtime／Device Typeを再検証します。専用lease receipt（receipt schema 2）ではcase前のeraseと、case後に観測した`Shutdown`を要求し、`unverified`などpassed以外のcleanupを拒否します。旧managerのreceipt（receipt schema 1）では作成・削除時刻、削除後のdevice/data不在、作成前／削除後の空き容量を再検証します。matrix schema v1ではこのfieldを持たせません。GitHubとproviderのpreflightは外部操作直前の証拠なのでverify.jsonへ含めず、pre-merge gateが別artifactとして検査します。

application変更のmatrixはbatch lifecycleが完成させたexact schemaです。top-levelは`schemaVersion`、`batchId`、`resolvedAt`、`xcode`、`runtime`、`cases`と任意の`scope`だけを持ちます。省略は`full`、`scope: iphone-ja`は1件で、nullや未知値は拒否します。schema v2 caseは`id`、`family`、`deviceType`、`locale`、`language`だけを持ち、contract・Evidenceとexact順序で一致させます。schema v1 caseだけがlegacyの`udid`を追加で持ちます。

検証時はGit top-levelから、Issueの信頼済みBase/HeadをJSONとは別の引数で渡します。

```bash
swift tools/validate-verify-json.swift \
  --file ".artifacts/issues/42/${HEAD_SHA}/verify.json" \
  --expected-issue 42 \
  --expected-base "${BASE_SHA}" \
  --expected-head "${HEAD_SHA}"
```

validatorは `--expected-head` が現在のGit Headと一致し、BaseとHeadが異なるcommitで、BaseがHeadの祖先であることを先に確認します。その後、verify.jsonのBase/Headが両引数と完全一致することを確認します。verify.json自身からGit検査範囲を選びません。verify.jsonは `.artifacts/issues/${issueNumber}/${headSha}/verify.json`、Issue contractは `.artifacts/issues/${issueNumber}/issue-contract.json`、matrixは `.artifacts/batches/${batchId}/simulator-matrix.json` のcanonical pathだけを許可します。

文書だけの変更では、次のexact representationを使います。省略したidentity、Issue contract、acceptance evidence、completed timeのfieldはapplication例と同じく必須です。

```json
{
  "schemaVersion": 1,
  "status": "not-applicable",
  "changeClassification": "documentation-only",
  "reason": "Only allowlisted Markdown documentation changed",
  "issue": 42,
  "baseSha": "fedcba9876543210fedcba9876543210fedcba98",
  "headSha": "0123456789abcdef0123456789abcdef01234567",
  "issueContract": {
    "path": ".artifacts/issues/42/issue-contract.json",
    "digest": "sha256:83346f064f2e8c2df561bc36b3440384621145b2189a5c6dc38966a100da2f6e"
  },
  "matrixFile": null,
  "matrixDigest": null,
  "executionRoute": "none",
  "xcode": null,
  "build": {"status": "not-applicable", "scheme": null, "warningsAdded": null, "project": null, "sourceTree": null},
  "tests": {"status": "not-applicable", "passed": null, "failed": null, "skipped": null},
  "cases": [],
  "visualEvaluation": {"status": "not-applicable", "findings": []},
  "acceptanceEvidence": [
    {"id": "AC-1", "status": "passed", "evidence": ["documents:spec consistency"]},
    {"id": "AC-2", "status": "passed", "evidence": ["links:swift tools/check-markdown-links.swift"]}
  ],
  "completedAt": "2026-08-21T13:00:00+09:00"
}
```

文書例外で許可する差分は、top-levelの `AGENTS.md`、`docs/` と `specs/` 以下のMarkdown、および旧top-level `README.md`の削除だけです（D-075）。NUL-safeなraw Git diffをrename検出なしで読み、追加・削除の両側を個別に検査します。Script、JSON、YAML、設定、asset、symlink、gitlink、実行bitを含むmode/type変更、allowlist外pathが一つでもあれば文書例外は使えません。文書例外はSimulatorやiOS Runtimeを必要としません。

`issueContract.fetchedAt` と `completedAt` は有効なISO 8601で、どちらも検証時刻から5分を超えて未来であってはいけません。さらに、`completedAt` は `fetchedAt` 以後でなければなりません。

PR本文にはverify.jsonの要約とdigestを記載します。shape／hardenではnot release-readyを明記します。反対モデルレビューを要求する`strict`／`release`では、`review.json`と`review-receipt.json`の対だけを正本として使います。

## 5. 実行手段

Codex環境でXcodeBuildMCPが利用できる場合、Project、scheme、Simulatorのsession defaultsを確認したうえでBuild、Test、UI操作、Screenshotを行います。利用できない場合は `xcodebuild` と `xcrun simctl` の決定論的なtoolsスクリプトを使います。

どちらの経路でも同じverify.jsonを生成し、実行経路を記録します。ツールが使えないことをTest成功へ読み替えません。

`executionRoute`は、visual-required CLIの`xcodebuild-simctl`、非visual shape／hardenの`xcodebuild-stage`、focused fastの`xcodebuild-focused`、文書例外の`none`を使います。

### 5.1 有界実行

すべての`xcodebuild`／Unit／UI Testは既定1200秒、`xcrun`／`simctl`は180秒、Swift validatorは600秒の有限timeoutを持ちます。各値は正の秒数へ明示overrideできます。timeout wrapperはcommandごとに新しいprocess groupを作り、そのgroupだけへTERM、5秒grace、必要時KILLを送ります。`killall`、Xcode終了、`simctl shutdown all`は行いません。

leaderの終了後もprocess groupを検査します。leaderが正常に終了した場合、残ったmemberが2秒以内に自然終了するのを待ちます。残っていればそのgroupだけへTERM、grace、KILLを送り、exit 122で失敗します。timeout、INT、TERMの後も、groupが空になったことを有界に確認します。KILL後もmemberが残る場合は、どの経路でもexit 123で失敗します。122と123の診断には、`stage`、wrapperが測った`elapsedSeconds`、`residualMembers`（残存数）を含めます。正常終了後の場合は`leaderStatus`、timeout／signal後の場合は`timeoutSeconds`も含めます。`--elapsed-file`を渡すと、wrapperは全経路で実測の経過秒数を書き込みます。`run_xcodebuild`、`run_xcrun`、`run_xcode_swift`はこの値をfailure messageの`elapsedSeconds`へ使い、設定したtimeout値を経過時間として書きません。

runnerが各caseで行う短いSimulator probe（installed containerの確認、起動直後と操作後の生存確認）は、`IOS_TEMPLATE_PROBE_TIMEOUT_SECONDS`（既定30秒）で打ち切ります。probeのtimeoutは`process liveness probe timed out`として、processが終了していた場合の`process liveness`と区別して記録し、失敗messageには実測の`elapsedSeconds`を入れます。検証lockのtimeoutも、lock取得からの実測時間を記録します。

timeoutはexit 124と`stage`、`elapsedSeconds`、`timeoutSeconds`を返します。runnerはそのattemptのactive Simulatorをallocation identityで回収し、削除確認後にprivate workspaceとIssue／Head lockを回収します。cleanup失敗時は枠とdurable recordを残し、成功形式の`verify.json`を発行しません。repository runnerは失敗／timeoutをIssue／Head／scope／attemptへ記録し、直接再実行を拒否します。`--retry-after-targeted <前回失敗test>`を指定した一度だけ、そのtestを先に診断実行し、成功時に同じcanonical suiteを再試行します。診断失敗または2回目のsuite失敗後は停止します。

## 6. 排他制御

ソース実装は独立Issueなら並行化できます。Simulator検証は各repository内では既存lockにより1ジョブずつ実行し、Mac全体では別repositoryを含めてiPhone／iPad合計最大4 allocation、同一session最大1 allocationをMac共通stateで原子的に強制します。一つのrunner内の複数caseは必ず直列です。lock順はrepository lock、Mac共通state lockで統一し、逆順に取得しません。これにより、Boot状態、Locale、アプリデータ、Screenshotの取り違えとdeadlockを防ぎます。

各worktreeは専用DerivedDataを使います。runnerは各attemptの中のDerivedDataを使い、runnerを通さない検証のBuild／Testは、D-084のとおりworktreeごとに1つの決まったDerivedDataを使い回し、`.xcresult`を読み終えたら消します。Issueの後片付けは、消したworktreeに結び付いたDerivedDataと検証の一時データを回収します。検証中にHead SHAが変わった場合、結果を破棄して新しいSHAでやり直します。

## 7. Pre-merge条件

`tools/premerge-gate.sh --repo OWNER/REPO --issue NUMBER --head-sha SHA` は、最初にdescriptor-boundな `merge-state.rb validate-worktree` を再利用し、durable stateが `approved-for-merge` であることを確認します。その後、caller repository、Issue、Branch、symbolic ref、Head、Base ancestry、canonical worktree、clean状態が一致するまで `gh` を実行しません。

gateはprimary checkoutのartifactをpathごとに読み直しません。Issue artifact directoryを診断modeではshared lock、`--merge-pr` modeではexclusive lockしたうえで、`.artifacts`、`issues`、Issue、Head、`provider-preflights` とreview imageの各componentを `openat` と `NOFOLLOW` で開いたままにし、次のleafをregularかつsingle-linkとしてsnapshotします。

- `state.json`
- `issue-contract.json`
- `${headSha}/verify.json`
- `${headSha}/review-packet.json`
- `${headSha}/review.json`
- `${headSha}/review-receipt.json`
- `${headSha}/review.diff`
- schema v2 packetが列挙するordered review image
- `github-preflight.json`
- contractが要求する各provider preflight
- Issue worktreeの `Config/ownership.yml`

同じdescriptor bytesを最後まで使い、終了前にheld descriptor、現在のpath inode、component identity、bytesとmetadataが変わっていないことを再確認します。特に`state.json`は`validate-worktree`が返したexact bytes digestとdev、inode、size、mode、nlink、mtime、ctimeをGate helperが`gh`より前に照合し、descriptorを終了まで保持します。検証直後のinode swap、same-inode rewrite、primary implementerまたはtransition timestamp変更に加え、保持中のsame-byte rewriteによるmetadata変更も拒否します。Swift validatorは `--expected-file-digest sha256:...` を受け取り、別processであってもgateが保持した `verify.json` のexact bytesを読んだことを証明します。

そのうえで次を検査します。

- 現在のHead SHA = verify.jsonのheadSha
- review-requiredの場合、現在のHead SHA = review.jsonのheadSha
- verify status = passedまたは正当なnot-applicable
- review-requiredの場合、review verdict = approved
- review-requiredの場合、schema v2 packet／result／receiptのexact bytes、Base／Head／Verify SHA、sealed routeから決まるprimary／reviewer model、固定launcher path／bytes、Issue contract digestが一致
- review-requiredの場合、approved reviewのFinding = 0、全Acceptance criteria = supported、`reviewedAt`がverify完了後かつ未来でない
- Acceptance criteriaの証拠欠落 = 0
- `gh issue view`のfixed fieldsがcaller Issueと一致し、許可されたIssue typeがexact一つ存在
- live Issue本文をshared Issue parserで再構成したcanonical contract bytesが `issue-contract.json` と完全一致
- `Application-fixture binding:`を持つ場合、packet-bound contract、actual diff、ownership marker、Baseから単調追加されたrepository-test manifest、runner project、`verify.json`のproject pathが同じsealed fixtureを示し、許可path／mode境界を逸脱していない
- Provider外部操作はproviderごとに一つ以下で、exact operationとenvironmentがIssueの五field operation blockに一致し、account/target、health、timestamp、digestが安全
- Providerのexecutor/account/targetはIssue contractと`Config/ownership.yml`のexact case-sensitive値に一致する。Supabaseは`organizationId`/`projectRef`、Cloudflareは`accountId`/`target`、Linearは`workspaceSlug`/`teamKey`、Vercelは`teamId`/`teamSlug`、ElevenLabsは`accountId`/`workspaceId`、App Store Connectは`teamId`/`bundleId`へ対応し、必要なtargetがnullまたは未設定ならfail closed
- Issue contractが`github.merge_pr`を宣言し、live Issueから再構成した構造化operation details digestもcanonical snapshotと一致
- `github-preflight.json`のaccountが`Config/ownership.yml`のloginと一致し、repository owner、`main`、URL、`github.merge_pr`、Issue、Head、digestが完全一致
- GitHub preflightがverify完了、review完了、`approved-for-merge` transitionのすべてより新しく、許容未来時刻を超えない

一つでも不一致ならマージしません。

診断用の上記commandはread-onlyです。最終mergeだけは `tools/premerge-gate.sh --repo OWNER/REPO --issue NUMBER --head-sha SHA --merge-pr PR_NUMBER` を使います。このmodeは全artifact descriptorとIssue directory lockを保持した同一process内でactive personal account、repository identity、fixed-field PR identityを再取得し、再度held path/inode/bytes/metadataとactual diffを照合してから、exact `gh pr merge PR_NUMBER --repo OWNER/REPO --squash --match-head-commit SHA` を実行します。Gate成功後に別processでPRを読み直してmergeする経路は禁止です。
