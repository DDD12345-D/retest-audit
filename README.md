# 复测对账

用 MoonBit 核对质检复测记录的转录答卷。库按零件、检验员、重复编号对齐，CLI 输出差异和核准记录对应的原文行。样例全部为合成文字，答卷均为手工构造。

## 离线复跑

需要 MoonBit `1.0.0-rc1+3c0520448` 和 Node.js。库和 CLI 没有注册表依赖，测试不调用模型。JS CLI 使用 Node 读 UTF-8 文件。

```sh
git clone https://github.com/DDD12345-D/retest-audit.git
cd retest-audit
moonc -v
moon check --frozen --deny-warn --target js
moon build --frozen --target js
moon test --frozen --deny-warn --target js
moon test --frozen --deny-warn --target wasm
moon run --frozen --target js cmd/audit -- --help
moon run --frozen --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/correct.tsv
moon run --frozen --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/swapped.tsv
moon run --frozen --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/converted.tsv
moon run --frozen --target js cmd/audit -- fixtures/incomplete.txt fixtures/incomplete-reference.tsv fixtures/missing.tsv
```

| 答卷 | 预期 |
|---|---|
| correct | 故意打乱行序，0 差异，交互均方 8 → 8 |
| swapped | 四个键不符，见原文第 6–9 行，交互均方 8 → 32 |
| converted | 8 项等价单位，0 差异，交互均方 8 → 8 |
| missing | 漏行、重复键、未测填零各一项，交互均方不可比 |

每份 `*.expected.txt` 保存完整输出。CLI 成功读入且完成核对时以状态 0 退出，差异从报告读取。输入无效会报错。

`--help` 和 `-h` 列出全部入口。未知选项或缺少参数时，CLI 在标准错误输出一行用法提示，并以状态 1 退出。文件名以 `-` 开头时可加 `./`。直接按位置传文件时，也可在所有文件名前加 `--`。

## 库的最小用法

在本地候选归档的消费项目中，将解包目录和消费项目都列入 `moon.work`。下面假设两者是同级目录。

```moonbit
// moon.work
members = ["retest-audit", "consumer"]
```

```moonbit
// consumer/moon.mod
name = "local/consumer"
import {
  "DDD12345-D/retest-audit@0.1.0",
}
```

```moonbit
// consumer/cmd/demo/moon.pkg
import {
  "DDD12345-D/retest-audit" @audit,
}
pkgtype(kind: "executable")
```

```moonbit
// consumer/cmd/demo/main.mbt
fn main raise {
  let source = "P1 Q1 repeat 1: 12 mm"
  let reference = @audit.parse_table(
    "part\toperator\trepeat\tvalue\tunit\tsource_line\tsource_quote\nP1\tQ1\t1\t12\tmm\t1\t12 mm",
    reference=true,
  )
  let raw_answer =
    #| {"schema_version":1,"records":[{"part":"P1","operator":"Q1","repeat":"1","value":1.2,"unit":"cm"}]}
  let candidate = @audit.parse_json_answer(raw_answer)
  let evaluation = @audit.evaluate(source, reference, candidate)
  println("correct=\{evaluation.score.correct_keys}/\{evaluation.score.reference_keys} unit_equivalent=\{evaluation.score.unit_equivalent}")
  println(@audit.show_evidence(source, reference, "P1/Q1/1"))
}
```

从 `consumer` 目录对 JS 和 Wasm 分别运行 `moon run --frozen --target js cmd/demo`
和 `moon run --frozen --target wasm cmd/demo`，两边都应给出 `correct=1/1 unit_equivalent=1`
和对应的第 1 行证据。此处演示的依赖来自本地归档。

## 比较两份答卷

在同一命令末尾再传第二份候选表。两份答卷都使用同一核准表和原文。

```sh
moon run --frozen --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/swapped.tsv fixtures/correct.tsv
```

本例 A 为 4/8，B 为 8/8。报告列出四个修复的键、没有新增回归的键，并保留两份
逐行详情及各自的交互均方。完整预期输出见 [pair.expected.txt](fixtures/pair.expected.txt)。

正确率的分母为核准表的唯一键数，包含标为 `未测` 的键。一个键必须恰好出现一次
且读数或测量状态相符才得分。`issues` 计有错的诊断条数，`bad_keys` 计至少
触发一条错误诊断的不同键，其中 `bad_reference_keys` 和 `extra_keys` 单列。

| 情形 | 对分数和计数的影响 |
|---|---|
| 漏行 | 核准键不得分，计一条问题及一个出错键 |
| 有记录但把实测值写成未测 | 核准键不得分，计一次漏测。真实的零也属于实测值 |
| 同键重复 | 每个重复键计一次重复诊断。核准键不得分，也不任选其中一条评分 |
| 额外键 | 不进分母，计一条额外键诊断。若同一额外键还重复，共两条问题、一个出错键 |
| 未测填零或填其他读数 | 核准键不得分，分别报未测填零或虚填数值 |
| 正确未测、正确真零 | 均正常得分，分别记到 `correct_unmeasured` 和 `correct_true_zero` |
| 等价单位 | 正常得分，单位换算提示不计问题 |

`FIXED` 和 `REGRESSED` 分别表示 A 到 B 消失和新出现的出错键。两版均出错的键
可从详细报告对照。漏行、额外键和重复都会使交互均方比较不可用。

## 批量评分

```sh
moon run --frozen --target js cmd/audit -- --batch fixtures/batch.tsv
```

[批次清单](fixtures/batch.tsv)是 UTF-8 TSV，表头依次为
`trial_id source reference candidate_a candidate_b`。每行对应一个独立试验，
路径相对于清单目录。同一个试验 ID 在一个批次只允许出现一次。同一试验的改写
不得另立 ID 重复计分。

两列候选默认为 TSV。清单可在末尾同时加 `candidate_a_format` 和
`candidate_b_format`，逐格填写 `tsv` 或 `json`。标为 `json` 时直接读取
版本 1 原始答卷，重复行照常参与核对。用
`moon run --frozen --target js cmd/audit -- --batch fixtures/batch-formats.tsv --json`
复跑两份原始 JSON 与两份 TSV 答卷的比较。遇到文件不可读、格式标记错误或
无效 JSON 时，整批预检失败并列出所在清单行，无批量得分。

批量报告保留逐试验得分、额外键计数和原文证据。总分分子是各试验的正确核准键
之和，分母是各试验的核准键数之和。相同文本键出现在独立试验时，每个试验各计一次。
同一试验内的额外键计入 `extra_keys` 和出错键，分母保持原核准键数。交互均方按
试验各算各的。

实测 A 的两个试验分别为 4/8 和 1/4，总体 **5/12**，有 1 个额外键。
B 分别为 8/8 和 4/4，总体 **12/12**。逐试验百分比的算术平均会把 A 算成
37.5%，按核准键加权是 41.67%。[批量预期输出](fixtures/batch.expected.txt)

用 `moon run --frozen --target js cmd/audit -- --check-batch fixtures/batch.tsv`
预检清单而不评分。它会同时列出清单列数、重复试验 ID、输入读取、表格格式和核准
行号问题。问题包含清单行号及对应字段。预检失败以状态 1 退出，无评分输出。
`fixtures/batch-invalid.tsv` 可复现多项错误。同样的预检也用于正式批量评分。
评分入口严格读取 UTF-8。无效字节会按输入角色报错，合法的 U+FFFD 字符仍可参与对账。

核准 TSV、候选 TSV、试验划分、批量清单、来源清单、盲测计划与入组表，以及答卷来源元数据 TSV，均接受文件开头的一个 UTF-8 BOM。字段内的 U+FEFF 按原字符处理。封存、冻结和凭据以原始文件字节为准，增删 BOM 会使已有记录失配。原文照原样读取，原始 JSON 答卷仍要求无 BOM。

在批量命令末尾加 `--json` 可输出 JSON。当前 `schema_version` 为 1，
`totals` 包含两版的正确键、核准键、问题数和额外键。每个试验记录
`fixed_keys`、`regressed_keys` 和两版的 `findings`。明细包含诊断码、
键、候选行数、数值和单位，以及有核准行时的原文行号与文本。
未测读数的 `value` 为 `null`，没有唯一候选读数时 `actual` 为 `null`。
交互均方不可比时 `interaction_ms` 为 `null`。

## 保存来源与离线重放

导入前保存原始 UTF-8 答卷和整理后的候选 TSV，另准备原文和人工核准表。
按[手工答卷清单](fixtures/provenance/manual.tsv)填写两列 TSV，表头为
`field` 和 `value`。每行声明一个字段。

| 字段 | 填写方式 |
|---|---|
| `trial_id`、`answer_id` | 使用已登记的试验 ID 和该答卷的 ID |
| `origin` | 手工答卷写 `manual`，模型答卷写 `model` |
| `model_id`、`model_version`、`prompt_version` | 模型答卷填已知标识或显式写 `unknown`。手工答卷三项均写 `not_applicable` |
| `raw_answer`、`normalized_answer`、`source`、`reference` | 依次填原始答卷、候选 TSV、原文、核准 TSV。路径相对于该清单 |

在项目根目录运行以下命令，将导入凭据保存在所选目录，再用它校验重放。

```sh
moon run --frozen --target js cmd/audit -- --import-answer fixtures/provenance/manual.tsv > manual-receipt.json
moon run --frozen --target js cmd/audit -- --replay-answer fixtures/provenance/manual.tsv manual-receipt.json
```

手工答卷重放得到 4 条错配，交互均方 8 → 32。将命令中的 `manual.tsv` 换成
[`model-sim.tsv`](fixtures/provenance/model-sim.tsv)，重新导入并重放可得
0 条差异、8 → 8。后一份原始文件由人模拟模型响应，只用于验证模型来源字段，
没有真实模型调用。

凭据 v1 固定试验和答卷声明、清单字节及四份文件的 SHA-256。请保留导入输出，
重放会重新校验这些字节，再对候选 TSV 评分。改动原始答卷或改变文件换行都会使旧
凭据失配。必填字段、原始答卷或任一输入缺失时命令失败。例如尝试导入
`fixtures/provenance/missing-raw.tsv`，会指出 `raw_answer` 无法读取并以状态 1 退出。
工具记录使用者声明并检查重放时的文件一致性，来源身份及原始答卷与整理表的语义
对应关系仍由使用者核准。

## 直接给原始 JSON 答卷评分

如果原始答卷符合本项目的 JSON v1 格式，可跳过手工整理 TSV。根对象只含
`schema_version: 1` 和 `records` 数组。每条记录须包含字符串
`part`、`operator`、`repeat`、`unit`，以及数值或 `null` 类型的 `value`。
JSON `null` 表示明确未测，数字 0 表示真零。缺字段或字符串数字会报错。
重复对象成员会被拒绝，数组里的重复记录则会保留并进入评分。复测编号是字符串，
例如 `"01"` 保留前导零。数值按库的有限 Double 和长度单位规则处理。

```sh
moon run --frozen --target js cmd/audit -- --json-answer fixtures/main.txt fixtures/main-reference.tsv fixtures/raw-json/swapped.json
moon run --frozen --target js cmd/audit -- --import-answer fixtures/raw-json/corrected-import.tsv > corrected-receipt.json
moon run --frozen --target js cmd/audit -- --replay-answer fixtures/raw-json/corrected-import.tsv corrected-receipt.json
```

[人工构造的原始 JSON](fixtures/raw-json/swapped.json)保留了四处归属错配，直接评分
报 4 条差异，交互均方为 8 → 32。配套的整理 TSV 被手工改对，旧式凭据重放仍按
整理 TSV 评分，得到 0 条差异、8 → 8。SHA-256 绑定文件字节，无法判断整理表是否忠实
转录了原始答卷。直接入口只接受上述项目格式，核准表仍需由使用者提供。

## 核对和回看原文证据

```sh
moon run --frozen --target js cmd/audit -- --check-evidence fixtures/main.txt fixtures/evidence/verified.tsv
moon run --frozen --target js cmd/audit -- --show-evidence fixtures/main.txt fixtures/evidence/verified.tsv '2/甲/1'
```

核准表可在 `source_line` 后增加 `source_quote`，每行填人工核准的非空原文引文。
引用行号不能越界或指向空行，引文必须实际出现在所指行。旧核准表仍可使用，只检查
行号和非空行。上述案例回看第 6 行。将首条引文错连到非空第 3 行的反例会报错：
`fixtures/evidence/wrong-line.tsv`。文字评分也应用相同证据检查。
引文命中只确认定位，不核验引文与数值或归属在语义上是否一致。

## 试验划分与 CI

[试验清单](fixtures/splits.tsv)按 `source_group_id` 明确记录同一原始试验的变体。
表头依次为 `trial_id source_group_id split source reference candidate`。
已有清单在 `trial_id` 后补上来源分组列。同源项可以有不同试验 ID，
但必须同属 `development` 或 `holdout`。同一试验 ID 的分组声明也必须一致。

```sh
moon run --frozen --target js cmd/audit -- --check-splits fixtures/splits.tsv
```

检查只使用显式声明。试验 ID 的相似程度、路径或原文内容均不参与推断同源关系。
存在跨组冲突时命令失败，提示来源分组和两条冲突行号。

首轮的 `trial-001`、`trial-002`
在开发集。新合成试验 `trial-003` 单独放入留出目录，3 个零件、2 名检验员、
每格 2 次复测。它是已知答案的留出样例，未用来声称盲测或模型泛化。后续同一
试验的原文改写及所有候选版本均沿用相同试验 ID 和分组。历史 A/B 只作统计回归。

非 2×2 的独立复算使用各零件的两人均值差 2、4、6。差的平均为 4，
两次复测下交互平方和为 `(2−4)² + (4−4)² + (6−4)² = 8`。
交互自由度为 2，所以交互均方为 4 mm²。

开发集的 [trial-004](fixtures/challenge/trial-004/) 合成难例保留完全相同的
换算后读数集合。一条与别处同为 10 mm 的记录被记入错误键，形成一处漏行和
一处重复；另有两条读数互换轮次。四个正确键混用 cm、um，均识别为等价，
总得分 4/8。若两条等值记录换位后每个键的读数完全相同，仅凭输入表无法区分。

仓库的 `.github/workflows/ci.yml` 固定官方 MoonBit `1.0.0-rc1+3c0520448`
与 Node.js `24.21.0`。在仓库根目录运行上面的检查、构建和测试命令，并加
`--frozen`。工作流同时比较双答卷 CLI 的完整输出。首轮 MoonExtract 对照使用
固定上游引擎源码、临时去除未使用联网依赖的清单和人工回放，独立于本项目的 CI。

## 封存留出答卷并离线重放

有固定的核准表和已保存的答卷时，先在试验划分清单中声明留出记录，再生成封存文件。答卷清单必须与一条留出记录的试验 ID、原文、核准表和计分用答卷路径一致。

```sh
moon run --frozen --target js cmd/audit -- --seal-holdout fixtures/splits.tsv fixtures/holdout/trial-003/answer.tsv > holdout-seal.json
moon run --frozen --target js cmd/audit -- --replay-holdout fixtures/splits.tsv fixtures/holdout/trial-003/answer.tsv holdout-seal.json
```

示例报告 12 条核准记录、12 条候选记录、0 个问题，二者交互均方均为 4 mm²。封存文件记录划分清单、答卷清单、原文、核准表、原始答卷、计分用答卷的 SHA-256，以及评分规则标识与预期报告。当前规则 `tsv-keyed-mm-anova-v1` 按零件、检验员、复测次数对账，数值统一为 mm，以 10⁻⁹ mm 作绝对比较容差。缺测与真零分别处理，平衡完整时才计算交互均方。

复核时使用先前保管的封存文件。任一输入字节、规则标识或实测报告出现差异，重放返回错误。封存校验覆盖这份答卷的报告，规则标识由项目维护。该格式当前使用 TSV 计分入口。

## 答卷产生前冻结评测

先准备试验划分清单、评测计划、原文、人工核准表和两版提示词。在收到答卷前运行 `--freeze-blind` 保存冻结文件。计划每次指定一个独立试验，路径相对计划目录。划分清单中预留的候选路径可以暂不存在。冻结文件绑定试验、声明的来源分组、计划、划分、原文、人工核准、两版提示词的字节和规则版本。请把核准表和冻结文件留在评测侧，转录时只提供原文与对应提示词。

下面的 `trial-005` 和两份答卷均为人工模拟，与用于事后回归的 `trial-003` 分开。命令全程离线。

```sh
f=fixtures/blind
moon run --frozen --target js cmd/audit -- --freeze-blind "$f/splits.tsv" "$f/plan.tsv" > blind-freeze.json
moon run --frozen --target js cmd/audit -- --score-blind "$f/splits.tsv" "$f/plan.tsv" blind-freeze.json "$f/response-a.json" "$f/response-b.json" > blind-report.json
moon run --frozen --target js cmd/audit -- --replay-blind "$f/splits.tsv" "$f/plan.tsv" blind-freeze.json "$f/response-a.json" "$f/response-b.json" blind-report.json
```

`raw-json-keyed-mm-anova-v1` 直接读取两份版本 1 JSON 答卷，共用上述逐键评分规则。模拟 A 为 2/4，B 为 4/4。若把 B 换成 `response-invalid.json`，仍会输出含四个核准键和 A 得分的报告，B 的诊断及原始字节摘要仍可复核。B 的评分和差值为 `null`，整个试验标为 `incomplete`，退出状态为 2。冻结文件或重放报告不匹配时退出 1，不输出评分。

使用时保管首次冻结的文件和原始 JSON 答卷。重放核对答卷摘要及完整报告。模式由操作者在计划中声明，`simulation` 用于模拟答卷，`model` 用于另行取得的模型答卷。冻结校验范围是当前清单内声明的分组和输入字节。实际盲测还依赖操作者在出题和转录环节隔离核准表，以及记录真实模型与版本。

### 冻结和汇总多个配对试验

用同一份试验划分清单和一张 `plan answer_a answer_b` TSV 入组表。每一行的路径都相对于入组表，可预留尚未生成的答卷路径。试验 ID、声明的来源分组和答卷文件位置在表内分别唯一。整批使用同一模式、同一对提示词版本。下列为人工模拟复跑命令。

Windows 上，预留路径仅大小写不同也会被拒，包含开启目录大小写区分的情况。程序在加载入组表时解析已有的目录链接，并核对已存在文件的身份，同一文件的链接也不能占两个槽。两个独立文件即使字节完全一致，仍各自计分。

```sh
f=fixtures/blind-set
moon run --frozen --target js cmd/audit -- --freeze-blind-set "$f/splits.tsv" "$f/set.tsv" > set-freeze.json
moon run --frozen --target js cmd/audit -- --score-blind-set "$f/splits.tsv" "$f/set.tsv" set-freeze.json > set-report.json
moon run --frozen --target js cmd/audit -- --replay-blind-set "$f/splits.tsv" "$f/set.tsv" set-freeze.json set-report.json
```

样例预定 3 项、共 7 个核准键。1 项完整，1 项 B 格式无效，1 项两边均缺答。A 有效覆盖 2 项、6 个键，答对 4 个。B 有效覆盖 1 项、4 个键，答对 4 个。唯一完整配对上 A 为 2/4、B 为 4/4，配对差为 +2 个键。整批差值为 `null`，评分和重放均以状态 2 退出并保留报告。零组完整配对时，配对差值也为 `null`。当全部完整时，整批差值才有数值。

报告始终列出全部预定试验及各自的核准键数。阅读版本得分时同时看 `valid_trials` 和 `valid_reference_keys`。比较两版时看 `paired` 的试验数和键数。重放不匹配或入组表变化时退出 1，不输出评分。

核对同分的两版时，用冻结文件、原始答卷和已保存的评分报告生成独立差异报告。

```sh
moon run --frozen --target js cmd/audit -- --diff-blind-set "$f/splits.tsv" "$f/set.tsv" set-freeze.json set-report.json
```

命令先按原输入重放并核对评分报告，再按试验列出 `fixed_keys`（A 错、B 对）和 `regressed_keys`（A 对、B 错），附两边有记录的诊断、核准读数和原文位置。同名键随各自试验报告。额外键由 `extra_keys.a` 和 `extra_keys.b` 单列。没有两份有效答卷的试验保留覆盖状态，`changes` 为 `null`。有未完成试验时仍输出已配对差异，退出状态为 2。报告核对失败时退出 1，无差异输出。原冻结、评分和凭据格式继续用于重放。

`fixtures/blind-diff` 的模拟样例有两个完整配对，每项都修复一键又新错一键，配对净差为 0。第三项只有 A 有效。该目录的 `diff.expected.json` 记录预期差异。

从冻结集合为指定的试验和版本导出转录输入。导出只包含指定版本的提示、原文、试验标识和共用答卷契约。A、B 使用同一契约，示例记录使用独立的占位内容。

```sh
moon run --frozen --target js cmd/audit -- --export-blind-request "$f/splits.tsv" "$f/set.tsv" set-freeze.json trial-006 a > trial-006-a.request.json
```

将导出的 JSON 作为转录侧输入并保留原始文件。每项报告的 `request_sha256` 按 CLI 输出的 UTF-8 字节计算，包含末尾的 LF。改编码、格式化 JSON 或将请求拆装到某个提供商的协议后，实际发送字节另行留存。这里记录的是离线导出文件的摘要，提供商收到的请求和实际使用的模型由操作者核对。

把收到的 JSON 答卷原样保存在入组表为该槽预留的位置。另填一份 UTF-8 TSV，列名依次为 `provider model model_version`。写明能够确认的版本，未知字段用 `unknown`。以下命令记录并核对试验、版本槽、模式、冻结文件、原始请求、答卷及来源声明。

```sh
moon run --frozen --target js cmd/audit -- --record-blind-response "$f/splits.tsv" "$f/set.tsv" set-freeze.json trial-006 a trial-006-a.request.json "$f/simulated-response-meta.tsv" > trial-006-a.receipt.json
moon run --frozen --target js cmd/audit -- --verify-blind-response "$f/splits.tsv" "$f/set.tsv" set-freeze.json trial-006 a trial-006-a.request.json "$f/simulated-response-meta.tsv" trial-006-a.receipt.json
```

凭据可记录收到的任意字节，包括之后会被判为无效的答卷。未收到答卷时没有答卷凭据，配对报告仍保留该槽。模型与版本字段来自操作者的声明，凭据核对文件绑定关系。独立的评分和重放仍按冻结集合中的原始答卷文件运行。

### 离线汇总调用用量

可按已冻结的试验与 A/B 槽登记每次调用，包括失败和重试。用量 TSV 的列依次为
`call_id trial_id variant status retry_of input_tokens output_tokens`。每行使用唯一
`call_id`，状态填 `success` 或 `failure`。首次调用的 `retry_of` 留空，重试填写同一槽较早一行的 ID。两类 token 数各填非负十进制整数，未知可填 `unknown` 或留空。

```sh
f=fixtures/blind-set
moon run --frozen --target js cmd/audit -- --blind-usage "$f/splits.tsv" "$f/set.tsv" "$f/freeze.expected.json" "$f/usage-simulated.tsv"
```

人工模拟中，A 的 4 次调用合计有 350 个已知输入 token（4/4 次）和 24 个已知输出 token（2/4 次）。B 的 3 次调用分别为 195 和 50，两列均覆盖 2/3 次。报告分别给出全部调用、失败和重试三组。失败的重试可同时进入后两组，两组小计有重叠。每行调用明细保留失败状态和重试关系。

报告按输入、输出分别列出已知与未知的调用数，已知小计使用十进制字符串，完全未知时为 `null`。记录的零仍计入已知覆盖。此命令只读取冻结集合和台账，原评分与冻结文件不受影响。

## 输入与统计范围

- 核准 TSV 列依次为 `part operator repeat value unit source_line`，候选表省略 `source_line`。原文行号从 1 开始，含标题行。表头和列用制表符分隔。键是非空文本，区分大小写，禁止 `/` 与 `|`。原文与核准表由使用者核准，程序检查行号可引用并回显原文。
- 读数支持有限实数或 `未测`。约定长度单位仅为 `mm`、`cm`、`um`，先换算成 mm，使用绝对容差 1e-9 mm。重复键单独计为错误，重复时不选一个候选值作比较。差异由核准键与数值确定，单看差值无法推断错配原因。
- 均方仅比较同一组键下完整平衡的有效测量。至少两个零件、两名检验员，每格有相同的重复编号集合且至少两次测量，单位统一为 mm。它是两因素交互均方，未提供完整量具 R&R 报告。
- 独立参考对 2×2×2 情形使用四格均值对比 `(m11 - m12 - m21 + m22)^2 / 2`。主例两表均值为 `10,12,16,22` 和 `10,12,22,16`，得 8、32。旧量具调研的 A/B 保存在独立 TSV 中，均值分别为 `10,12,16,22` 和 `9,13,17,21`，得 8、0。
