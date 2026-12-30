# 复测对账

用 MoonBit 核对质检复测记录的转录答卷。准备原文和人工核准表，工具按零件、检验员和复测编号对账，指出错配及原文位置。下方快速上手使用合成样例。

[下载复测对账演示](https://raw.githubusercontent.com/DDD12345-D/retest-audit/main/.github/demo/retest-audit-0.1.5-zh.mp4)（0.1.5，1 分 32 秒，MP4，中文合成旁白） · [字幕](https://github.com/DDD12345-D/retest-audit/blob/main/.github/demo/retest-audit-0.1.5-zh.srt)

八个读数都在，为什么只对了四个？跟着演示从差异清单查回原文，看看两名检验员的读数互换后，交互均方为什么会从 8 变成 32 mm²。

项目的原创代码、文档和自创合成样例均采用 [MIT 许可证](LICENSE)。

## 三条命令读懂报告

在源码根目录使用 MoonBit RC3 和 Node.js 24.21.0。第一条复现演示，第二条对比同一核准表下的 A、B 两份答卷，第三条解释 A 的交互均方为何不可比。

```sh
moon run --frozen --target js -j 1 cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/swapped.tsv
moon run --frozen --target js -j 1 cmd/audit -- fixtures/incomplete.txt fixtures/incomplete-reference.tsv fixtures/batch/missing-extra.tsv fixtures/batch/incomplete-correct.tsv
moon run --frozen --target js -j 1 cmd/audit -- --explain-interaction fixtures/incomplete.txt fixtures/incomplete-reference.tsv fixtures/batch/missing-extra.tsv
```

1. **先查原文。** [第一份报告](fixtures/swapped.expected.txt)中 `reference=8 candidate=8` 指行数。四个键的值错配，见第 6–9 行。`INTERACTION_MS` 中的 8 和 32 是均方，单位为 mm²。
2. **按核准键算分。** 第二条输出 A 的 `correct=1/4 issues=4`。漏行、重复、未测填零各错一个核准键，另有一个额外键。B 得 4/4，修复三个键（`FIXED`），删去额外键（`EXTRA_REMOVED`）不加分。反向比较会列为 `REGRESSED` 和 `EXTRA_ADDED`。
3. **另查可比性。** 第三条返回 `comparable=false`。核准侧有未测，即使 B 全对也不可比。比较要求两侧键一致、无重复、全有读数。至少要有两个零件和两名检验员，每个组合的复测编号集合相同，且至少有两个编号。键不匹配看 `comparison_issue`，未测、缺格或数值越界看各侧的 `issue`。

| 核对项 | 怎么判断 |
| --- | --- |
| 得分 | 每个核准键恰好匹配一条记录，且测量状态、读数符合规则，才得 1 分。正确键数等于核准键总数减 `bad_reference_keys`。 |
| 额外键 | 满分仍要看 `extra_keys`。额外键不进分母。同一额外键重复时计两个问题、一个额外键，不能用分母减 `issues` 算得分。 |
| 未测与真零 | TSV 的 `未测`、JSON 的 `null` 表示明确未测，双方一致就得分。数字 `0` 是实测值。漏掉整行、把实测填成未测、把未测填成零分别报 `MISSING_ROW`、`MISSING_MEASUREMENT`、`UNMEASURED_AS_ZERO`。 |
| 输入与证据 | 三段键按原字符匹配，纯空白无效。核准表的 `source_line` 从 1 起。判断首行是否空白时忽略一个起始 BOM。引文按原字符匹配，回显保留原文。用 `--show-evidence` 核实引文包含读数和归属。 |
| 退出码 | 上述三条均退出 0，表示核对完成。普通核对输入无效或盲测冻结校验失败时退出 1。盲测集合评分遇缺答或无效答卷会退出 2，保留报告。 |

## 安装和版本

本页对应 0.1.12。冻结盲测时，程序按完整键筛查原文和两版提示中的核准记录。只在筛查时忽略读数、未测标记和单位两端的 Unicode 空白。三段键保留原字符。若旧材料包含先前漏检的核准行，新版重放时也会拒绝。若多行命中，诊断仍指向核准表中顺序最靠前的那一条。批量核验调用关联时，共用台账的各条关联仍要逐项重放请求、答卷和回执。详见[盲测输入与筛查边界](docs/命令参考.md)。

普通双答卷比较和 `--batch` 在判分时为同一试验的两份答卷共用核准表索引，按需计算一次核准侧均方。盲测按答卷槽位分别计算。各份答卷仍独立判分。普通文本报告会标出均方数值越界的一侧。看到 `candidate=UNDERFLOW_MEAN_SQUARE` 时，答卷得分仍然有效，极小的正均方无法用双精度浮点数表示。用 `--explain-interaction` 查看两侧原因。逐键判分仍采用绝对差不超过 10⁻⁹ mm 的规则。详见[更新记录](CHANGELOG.md)。

[Mooncakes 模块](https://mooncakes.io/docs/DDD12345-D/retest-audit) 提供库安装。在消费项目的模块根目录执行：

```sh
moon update
moon add DDD12345-D/retest-audit@0.1.12
```

在使用该库的 `moon.pkg` 中添加 `import { "DDD12345-D/retest-audit" @audit, }`。库可在 JS 和 Wasm 使用，[消费示例](docs/命令参考.md)演示如何调用 `@audit.evaluate`。离线 CLI 使用 JS 和 Node.js，请从源码根目录运行。

从 0.1.0 升级时，注意 0.1.1 的批量关联检查和附评分报告的用量查询在配对不完整时会保留报告并退出 2。单次调用关联成功不代表整批完成。请检查评分报告的 `complete` 是否等于 `planned`。

**从 0.1.9 升级时请检查两件事。**

- `--check-blind-links` 会同时核对各份台账里的同一 `call_id`。例如两个槽分别验证成功，一份台账却把另一份中的同一次成功调用记为失败，整批会退出 1。合法追加和补填未知用量仍可重放，每份关联必须保留它原来绑定的台账。详见[命令参考](docs/命令参考.md)。
- Windows 上，即使文件名转小写后相同，只要能确认是两个不同的普通文件，两份答卷就可以分别计分。原文、提示词与核准表之间也按这个规则判重。指向同一文件的硬链接仍会被拒绝，原文和提示词仍需通过内容检查。预留空槽时请使用易区分的文件名。

下列示例从源码或解包后的模块根目录运行，使用 MoonBit `1.0.0-rc3+59b6157b9` 和 Node.js `24.21.0`，可离线执行。完整检查见[命令参考](docs/命令参考.md)和 [CI](https://github.com/DDD12345-D/retest-audit/actions/workflows/ci.yml)。

## 一条核准记录，为什么满分还有问题？

原文只记录了第 1 次复测，读数是 12 mm。答卷把它写成了等价的 1.2 cm，又多写了第 2 次复测。运行[最小示例](examples/extra_record/main.mbt)查看差异。

```sh
moon run --frozen --target js -j 1 examples/extra_record
moon run --frozen --target wasm -j 1 examples/extra_record
```

两个后端都应输出

```text
correct=1/1 unit_equivalent=1 extra_keys=1
EVIDENCE P1/Q1/1 | line=1 | P1 Q1 repeat 1: 12 mm
```

正确率的分母只含核准键。多写的一条记录单列在 `extra_keys`，交付时要同时核对这两项。第二行给出了第 1 次复测的核准依据。

## 读数计为正确，为什么等价换算是 0？

核准值仍为 12 mm。用三份单行答卷分别对账，比较精确换算、刚好落在容差边界、超出容差三种情况。

```sh
moon run --frozen --target js -j 1 examples/reading_tolerance
moon run --frozen --target wasm -j 1 examples/reading_tolerance
```

两个后端分别输出

```text
1.2 cm   correct=1/1 unit_equivalent=1 issues=0
1.2000000001 cm   correct=1/1 unit_equivalent=0 issues=0
1.2000000002 cm   correct=0/1 unit_equivalent=0 issues=1
```

第二份答卷换算后相差 10⁻⁹ mm，仍计为正确。只有双方都有读数、单位不同、换算后数值完全相等时，`unit_equivalent` 才增加。第三份相差 2×10⁻⁹ mm，产生 `VALUE_MISMATCH`。比较两版答卷时先看 `issues` 和额外键，再回到核准行查看错值。

逐键判分允许容差。冻结试验时按完整核准记录做精确查重，近值副本仍需人工核对。详见[命令参考](docs/命令参考.md)。

## 准备比较两版提示词

先冻结试验、核准表和两版提示词，再导出各自的原文、提示和答卷契约。离线示例用一个试验模拟缺答、部分完成和完整配对。

读集合评分报告时先比对 `complete` 和 `planned`。只有两侧答卷都有效的试验才进入 `paired`。配对不全时，整批差值 `overall_delta_correct` 为 `null`。没有完整配对时，连 `paired.delta_correct` 也为 `null`。已提交的合法空数组 `"records":[]` 会按全漏行计分，缺文件则算缺答。

<details>
<summary>展开查看冻结、导出和分阶段评分命令（POSIX Shell）</summary>

```sh
(
set -e
f=fixtures/blind
run=$(mktemp -d)
mkdir "$run/empty"
for file in splits.tsv quick-set.tsv plan.tsv source.txt reference.tsv prompt-a.txt prompt-b.txt; do
  cp "$f/$file" "$run/empty/"
done
moon run --frozen --target js -j 1 cmd/audit -- --freeze-blind-set "$run/empty/splits.tsv" "$run/empty/quick-set.tsv" --require-empty-slots > "$run/freeze.json"
for variant in a b; do
  moon run --frozen --target js -j 1 cmd/audit -- --export-blind-request "$run/empty/splits.tsv" "$run/empty/quick-set.tsv" "$run/freeze.json" trial-005 "$variant" > "$run/request-$variant.json"
done

review() (
  stage=$1 expected=$2 status=0
  moon run --frozen --target js -j 1 cmd/audit -- --score-blind-set "$run/$stage/splits.tsv" "$run/$stage/quick-set.tsv" "$run/freeze.json" > "$run/$stage.report.json" || status=$?
  test "$status" -eq "$expected"
)
review empty 2

cp -R "$run/empty" "$run/partial"
cp "$f/response-a.json" "$run/partial/a.json"
cp "$f/response-invalid.json" "$run/partial/b.json"
review partial 2

cp -R "$run/empty" "$run/complete"
cp "$run/partial/a.json" "$run/complete/a.json"
cp "$f/response-b.json" "$run/complete/b.json"
review complete 0
printf '%s\n' "$run"
)
```

</details>

| 阶段 | 保存的报告 | 预期 |
| --- | --- | --- |
| 缺答 | `empty.report.json` | 计划 1 项、4 个核准键，两版均缺答 |
| 部分完成 | `partial.report.json` | A 为 2/4，B 格式无效，整批差值为空 |
| 完成 | `complete.report.json` | A 为 2/4，B 为 4/4，整批差值为 +2 |

前两个阶段退出 2，完成后退出 0。更正答卷时，用新目录保存修订件与新报告。旧目录保留原始收到的字节和当时的报告，以便分别用同一冻结文件重放。转录侧只需对应的 `request-a.json` 或 `request-b.json`。

[命令参考](docs/命令参考.md)包括输入格式、旧样例、库消费、批量评分、证据回看、重放、配对差异和用量台账。终端可运行 `moon run --frozen --target js cmd/audit -- --help` 查看全部入口。

## 如何解读 107、108 的重放结果

[十二月原始档案与复现命令](docs/holdout-107-108/README.md)保留了两组合成原文和操作者留存的四份答卷。原实验使用 0.1.0（`26631a3`），可用 0.1.1 至 0.1.12 重放。两版提示词在 107 各答对 8/8，在 108 各答对 6/6。107 的两份答卷逐字节相同。两组平局不足以判断提示词优劣或推断生产环境准确率。

原档案中“独立留出”和“收答前人工核准”沿用当时的操作者记录，复核时请注意以下证据边界：

- **来源选择。** 本批只计入 [107 和 108 两个来源组](docs/holdout-107-108/splits.tsv)。101–106 用于开发或前期复核，未计分。每个同源组只选一个代表是入组规则。公开档案未包含早期六份原文及完整的候选筛选记录，无法据此独立核实是否存在改写、是否曾用于调试或提示中是否泄漏答案。
- **核准与时间。** 2026 年 12 月 16 日北京时间，操作者留存的对照表在 23:48:05 仍写“待本人核准”，[before.json](docs/holdout-107-108/before.json) 在 23:49:32 登记负责人确认，[audit.json](docs/holdout-107-108/audit.json) 记录首题于 23:50:37 发出。对照表未随源码发布。上述记录无签名或第三方时间认证，不能独立证明本人逐项核准或实际冻结顺序。
- **模型与用量。** 操作者记录选择了 `deepseek-flash`，精确后端版本未知。用量取自留存事件。公开材料没有服务端会话凭证或账单，不能独立核实生成过程或扣费。

在源码根目录运行 `node docs/holdout-107-108/verify.cjs --self-test`，可核对清单中的 49 项、四次调用及用量，并检查错误清单和用量偏差能否被拒绝。请另存可信的提交号或归档摘要，防止脚本和数据一起被替换。

## 开源对照

[MoonExtract 0.2.0（固定提交 706a56b9）](https://github.com/Atman-Angle/moonextract/tree/706a56b9fecc518d7ababa2463ec3145ea00512c) 采用 [Apache-2.0](https://github.com/Atman-Angle/moonextract/blob/706a56b9fecc518d7ababa2463ec3145ea00512c/LICENSE)。仅在仓库外调用其公开引擎，离线回放人工构造的数字引文。上游源码没有移植到本项目，运行本库和 CLI 均不依赖 MoonExtract。

在上面的合成错配案例中，八条数字引文都能定位且数值核验通过。再按零件、检验员、复测编号对账，仍有四条读数归错检验员。这项对照只说明该样例中数字与归属需要分别核对。
