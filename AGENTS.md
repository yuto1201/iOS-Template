# iOS-Template agent contract

このファイルは Codex と Claude に共通する、短く変更頻度の低いルールだけを定めます。詳細はリンク先を正とします。`CLAUDE.md` は作成しません。

## 読む順番

1. `specs/README.md`
2. 担当 Issue が参照する `specs/` 文書
3. `specs/decisions.md`
4. `docs/AUTHORITY.md`
5. `docs/security.md`
6. `docs/workflow.md`
7. `docs/verification.md`
8. 反対モデルレビュー時は `docs/agent-contracts/review-packet.md`

確定仕様と矛盾する実装をしないでください。未決事項が受け入れ条件を変える場合は `blocked:user` とし、実装を始めません。

## 絶対ルール

- 1 Issue = 1 Branch = 1 PR。
- `main` へ直接コミットまたは直接 Push しない。
- Issue の受け入れ条件外へ機能を広げない。
- ClaudeとCodexのどちらでも通常の仕様化・実装・検証・外部操作を担当できる。3Dモデル、mesh、material、rig、animationの作成・生成・形状変更は[3D Asset skill](.agents/skills/ios-design-3d-asset/SKILL.md)に従い、経路をモデルの複雑さで選ぶ（D-082）。ごく単純な形はClaudeがBlenderで直接作れる。単純なモデルと部品の単純な動きは、Codexの`gpt-6.1-sol`（reasoning effort `xhigh`）が作る参照画像と`gpt-6.3-astra`（reasoning effort `xhigh`）が作るモデルをClaudeが評価して修正を往復させて作り、複雑で高い品質が必要なモデルと骨格で動くモデルだけを、ユーザーまたはClaudeがブラウザでTripoを操作して作る。Tripoのログイン、プランや課金の変更、認証情報の入力はユーザーが行い、クレジットを使う操作は毎回ユーザーの承認を得る。どの経路で作ったassetも形式検証、統合、Build／Test、視覚確認を行い、Issue／PR証拠にauthoringの経路を記録する。
- リポジトリのルートに置く文書は`AGENTS.md`だけとし、`README.md`を置かない。`README.md`はフォルダ内の説明が必要な場合（例：`docs/README.md`）だけに使う。
- `AGENTS.md`を書き換えるときは、変更する文面をユーザーに示し、merge前に必ず承認を得て、その承認をIssueのコメントに記録する。
- 新しいアプリでは目的・方向性と4つのIdentity値を確定してIdentity bootstrapを完了した後、最初のユーザー向けUI `shape`より前に[App Icon skill](.agents/skills/app-icon/SKILL.md)でシンプルな画像生成候補を2案作り、ユーザーが明示選択した1案だけをAppIconへ組み込む。選択待ちは`blocked:user`とし、独立した非UI作業は止めない。アプリアイコン選択はUI Direction Gateの承認として扱わない。
- 新しいアプリではIdentity bootstrap完了後かつ主要Feature Issueの計画・Claim前に[System Experiences Planning skill](.agents/skills/ios-system-experiences/SKILL.md)を使い、Widget、Live Activities、Dynamic Island、Controls、Siri／App Intentsの5面をすべて`adopt-now`、`defer`、`not-applicable`、`blocked:user`のいずれかへ分類する。採用は一律必須にせず、最終判断はユーザーへ残す。App Icon Issueとは並行できるが、採用するsystem UIの実装Issueは完了済みplanning Issueへ依存し、独立した非UI作業は止めない。
- 現在のユーザーが対象範囲のHTML比較を明示した場合は確定方向の有無にかかわらず最優先で[UI Direction skill](.agents/skills/ui-direction/SKILL.md)を使い、明示省略は現行性、scope、権限、理由が明確で比較指示と矛盾しないときだけ通常判定を上書きする。それ以外は、exact hierarchy／flowを覆う確定方向があればconfirmed-direction reuse、覆う方向がなく対象方向が未確定かつ最初のユーザー向けUI、ルートnavigation／information hierarchyの新設・変更、主要flowの大幅な再設計のいずれかならGate、方向未確定かつその3 triggerなしならAcceptance criteriaがhierarchy／navigation／primary-flow interactionを決めない範囲だけbounded direction-neutralとし、曖昧ならGateを実行する。
- cutover後にClaimするcontractは、既存Acceptance criteria全体でexactly oneの有効な宣言を持つ。一つのAC本文先頭（`AC-*:`直後）をexact `UI-direction route: <route>; Scope: <nonempty>; Reason: <nonempty>`で開始し、routeは`comparison`、`explicit-skip`、`confirmed-direction reuse`、`bounded direction-neutral`、`not-applicable`だけを許可する。固有事実はReason後へ続け、prefix外のroute語は数えない。確定anchorを`Spec anchors`、選択前提をDependenciesへ置く。cutover後のIdentity bootstrapと純非UIは`not-applicable`を宣言し、`UI verification`はexact `Not applicable`だけ、scope／非UI理由はGoal／In scope等と宣言、関連product／spec anchorは`Spec anchors`へ分け、UI方向anchorを要求しない。UI Issueの3 field `UI verification`はlive guidanceであり、最終reviewの正本にしない。
- D-030 cutoverは`2026-09-06T00:31:41Z`。封印済みcontractの`fetchedAt`がこれより前で、Acceptance criterion本文がexact `UI-direction route:` prefixで始まる宣言候補がゼロの場合だけpre-D-030 legacyとし、routeを推測せず、HTMLやroute宣言を遡及要求せず、contractを変更・再封印しない。cutover前でも候補が一つ以上あれば通常検証へ進み、候補がexactly oneで許可routeと非空Scope／Reasonを持つ完全な宣言でなければrejectする。cutoverと同時刻以降とcutover後のpre-Claim Issueにも同じexactly-one／完全性を必須とする。prefix外のroute語は候補に数えない。
- release unitへ属する新規Issueは、既存Acceptance criteriaの一つをexact `Release-phase binding: <canonical JSON>`で開始し、Git管理下のimmutable phase recordへrelease identifier、revision、Phase、scope、route、work kind、path、digestを束縛する。Phase-aware `implementation`は前Phase出口を満たすまでClaimしない。`research`／`draft`と理由付き`independent`だけを非実装laneとして進められる。bindingのない既存contractは`legacy-unbound`のまま扱い、推測、遡及追記、再封印をしない。
- provider統合をTemplateAppやroot projectへ入れずに検証するapplication Issueは、必要な場合だけ既存AC一つをexact `Application-fixture binding: <canonical JSON>`で開始する。`tracked-fixture-v1`はschema 1の`fixtureRoot`、`project`、`route`、`schemaVersion`、`skillRoot`、`toolPaths`だけを辞書順で持ち、`fixtureRoot`を`tools/tests/fixtures/`配下へ限定してClaim時に封印する。利用Issueは#121と#122を直接Dependenciesへ置き、双方が`state:done`になるまで承認またはClaimしない。`skillRoot/application-fixture.json`はbinding JSONと改行なしでexact一致するprovider ownership markerとし、Baseのfixture、skill、tool、Claude aliasへの後付け所有権を許可しない。Headではprovider `SKILL.md`、全tool、exact Claude aliasの実体も検証する。`Config/repository-tests.json`を変更する場合はBaseのschema、head-all設定、全既存rule／testをexact保持し、safeなprovider固有rule／testだけを追加する。`shape / strict / iphone-ja`またはapplication `harden / strict / targeted`と完全かつ`visual:` mappingのない`Verification`を必須とし、workflow-only、release、binding宣言pathとroute固定の`docs/README.md`／`Config/repository-tests.json`以外、live app／root project、削除／rename／gitlink／不正modeを許可しない。bindingなしの既存application Issueは従来経路を維持し、例外を推測しない。
- 実行していない Build、Test、Simulator 操作を成功として報告しない。
- `release`または`strict`は反対モデルの承認を必須とする。`shape`／`harden`の`standard`は、現在Headの段階別証拠でマージできる。
- 反対モデルの既定pairはCodex primary→Claude、Claude primary→Codexとする。例外はsealed Acceptance criterionがexact `Opposite-review route: grok-fallback; Primary: codex; Reviewer: cursor-grok-4.6-xhigh; Approval: user-explicit; Reason: <nonempty>`で始まるexactly oneの宣言を持つIssueだけで、Codex primary→exact Grokを固定read-only launcherから使える。silent fallback、Claude primaryからのGrok利用、任意model、自己承認は許可しない。
- マージはIssueで指定されたCodexまたはClaudeが `--squash` と Head SHA 照合を使って実行する。
- ユーザーの既存変更、認証情報、生成物を上書きまたは削除しない。

## 外部操作の権限

ClaudeとCodexは同じ権限を持ち、どちらもローカル作業と認証済み外部操作を実行できます。権限はモデル名ではなく、`Config/ownership.yml`の許可済みアカウント／target、Issue contractのoperation／Executor、環境、Head SHA、ユーザー承認で決まります。

外部操作の直前に実行モデルがアクティブなアカウントと対象リソースを完全一致で確認します。指定外アカウント、未設定target、曖昧な認証sessionでは操作しません。詳細は `docs/AUTHORITY.md` を参照してください。

## Delivery stageと標準検証

新規Issueに`shape`、`harden`、`release`のDelivery stage、Time budget、理由を明示します。Delivery profileは危険度、Delivery stageは成果物の成熟度を表し、混同しません。stage未指定のClaim済みIssueはbyte互換のため従来のprofile／scope gateを維持します。

- `shape`: 操作可能な主要導線を短時間で作る。標準は120分、Build、重要Unit Test、日本語iPhone 1条件のSmoke Test。画像評価、4条件、正式反対モデルレビューを要求せず、`release ready`と報告しない。
- `harden`: 承認済みの形に対し、保存復旧、特定画面のDynamic Type、VoiceOver、localization、Dark Mode、性能、回帰など一つの問題を狭く改善する。`targeted`なcaseだけを検証し、無関係な品質項目を同じIssueへ集めない。
- `release`: リリース候補Headへ従来の完全品質ゲートを適用する。4条件、Light/Dark、Dynamic Type、VoiceOver、44pt、目視、統合UI Test、同一Head証拠、反対モデルレビュー、premerge、提出前確認を必須にする。

Release PhaseはDelivery stageとは別に扱う。Phase 3は日本語iPhoneの主要機能と軽量検証、Phase 4は英語／iPadの対象拡張、Phase 5は完全品質、Phase 6は同一candidateに対する証拠適用判断と公開準備を担当する。Phase 6のApp Storeの画像、動画、文言は、このMacの共通スキル`appstore-creative`とApp Storeのワークスペース（D-106。場所は対応表）で考えて作り、ユーザーの選択を経て`ja`／`en-US`を分離して納品する。アプリは納品物を`appstore-intake`スキルで取り込んで確かめ、採用したものを保管する。iPhone・iPadとも撮影と録画は検証済み既存撮影経路の専用deviceを使い、共通Simulator資源管理、全画像監査、package／upload／submitの独立gateを維持する。

すべてのstageで、コンパイル可能性、重要な金額・日付・保存ロジック、データ非破壊、秘密・個人情報の非保存、ユーザー所有ファイル保護、Scope境界、実行結果の正確な報告を省略しません。`strict`対象の認証・migration・本番データ・課金・法務・workflow gateは、stageが早くても対象別安全確認と必要な承認を維持します。

検証は対象Test、関連回帰、stage標準、release完全検証の順に広げます。通常開発の対象testは1 command 300秒、Issue完了用`targeted` repository suiteはaggregate 900秒で停止します。Xcode、Test、Simulator操作は必ず有限timeoutで実行し、timeout時は当該呼び出しのprocess groupと所有Simulatorだけを回収します。同一Issue／Head／scopeの失敗後は直接再実行せず、対象test診断後の再試行1回までで停止します。

`shape`は`iphone-ja`、applicationを検証する`harden`はcanonical部分集合の`targeted`、`release`は`full`を使用します。repository testの`targeted`は既知domainの関連testだけを選び、manifest、runner、tracked test、複数domainを理由に全件へ自動昇格しません。未知pathは開始前に停止し、`head-all`／`base-and-head`と4条件検証はrelease、nightly相当の明示実行、またはユーザーのIssue contract上の明示要求に限定します。未確認の条件は延期・未検証として報告します。

workflow-onlyで扱えるApp Store関連変更は、exact allowlistのlocal guidance、非認証capture producer、非認証legal-page handoff producer、非認証のread-only source-preparation producerとそのexactなversioned-format guidance／enumerated helpers／直接regression test、D-059に従い後続Issueがexact列挙するasc adapterのtool／helper／fixture／直接regression test、D-077とD-106に従い後続Issueがexact列挙する非認証creative producer（拡張層、録画と品質確認）と納品物の取り込み（`appstore-intake`）のtool／helper／fixture／直接regression test、D-079に従い後続Issueがexact列挙する提出の要件（`App Store/submission/requirements.json`）とそのfixture／直接regression testだけです。実アプリmetadata内容、採用画像asset、signing、provider実装、TestFlight、external operationはrelease経路から移しません。

UI方向比較のHTMLは選択を助ける作業artifactであり、仕様の正本、pixel仕様、Build／Test／Simulator／画像評価の証拠にはしません。実装は選択した情報階層、主要導線、状態とaccessibility意図をnative SwiftUIへ翻訳します。

- 専用 iPhone（iOS 27.0 の iPhone 17 Pro）、英語
- 専用 iPhone（iOS 27.0 の iPhone 17 Pro）、日本語
- 専用 iPad（iOS 27.0 の iPad Pro 13-inch (M5)）、英語
- 専用 iPad（iOS 27.0 の iPad Pro 13-inch (M5)）、日本語

AI検証とApp Store撮影は、repository専用の上記2台だけを使う。Templateは`iOS-Template iPhone 17 Pro`と`iOS-Template iPad Pro 13-inch (M5)`、派生アプリは表示名を前置した同じ機種とする。ただし専用の2台を持たないアプリは、Macの管理者が用意する共有の2台（`Shared iPhone 17 Pro`と`Shared iPad Pro 13-inch (M5)`）を宣言して使え、ほかのleaseが使用中のときは来た順に待つ（D-098）。どちらもApp Storeの必須画像サイズで撮影できる機種である。deviceを作成、clone、rename、削除せず、専用device以外を起動・erase・install・test対象にしない。ただしTemplateのリポジトリだけは、`Config/development-device.json`が名前で宣言するユーザーの開発用の実機1台へ、開発用の署名でビルドしてinstallできる。起動・test・eraseはせず、AIの検証の証拠にしない（D-086）。各caseの前に専用deviceをeraseし、testは`-parallel-testing-enabled NO`で実行する。詳細はD-063、D-070とD-079。

ユーザーの実機確認は AI の完了条件に含めません。詳細は `docs/verification.md` を参照してください。
