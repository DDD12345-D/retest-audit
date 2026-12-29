# 复测对账

用 MoonBit 核对质检复测记录的转录答卷。准备原文和人工核准表，工具按零件、检验员和复测编号对账，指出错配及原文位置。下方快速上手使用合成样例。

[下载复测对账演示](https://raw.githubusercontent.com/DDD12345-D/retest-audit/main/.github/demo/retest-audit-0.1.5-zh.mp4)（0.1.5，1 分 32 秒，MP4，中文合成旁白） · [字幕](https://github.com/DDD12345-D/retest-audit/blob/main/.github/demo/retest-audit-0.1.5-zh.srt)

八个读数都在，为什么只对了四个？跟着演示从差异清单查回原文，看看两名检验员的读数互换后，交互均方为什么会从 8 变成 32 mm²。

项目的原创代码、文档和自创合成样例均采用 [MIT 许可证](LICENSE)。

从源码根目录运行下面的命令即可复现视频中的错配。使用 MoonBit RC3 和 Node.js 24.21.0。

```sh
moon run --frozen --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/swapped.tsv
```

预期输出含 `issues=4` 和 `reference=8 candidate=32`。退出 0 表示已完成核对，有无错配要看报告。可对照[预期输出](fixtures/swapped.expected.txt)，按报告回查原文第 6–9 行。

## 安装和版本

本页对应 0.1.6。构建与测试使用 MoonBit RC3。新版修复了大型稀疏交叉表的缺格诊断，并将等试验权正确率的舍入推迟到最终展示，调换试验顺序不会改变结果。逐键判分仍采用绝对差不超过 10⁻⁹ mm 的规则。旧数据核查方法见[迁移说明](CHANGELOG.md)。

[Mooncakes 模块](https://mooncakes.io/docs/DDD12345-D/retest-audit) 提供库安装。在消费项目的模块根目录执行：

```sh
moon update
moon add DDD12345-D/retest-audit@0.1.6
```

在使用该库的 `moon.pkg` 中添加 `import { "DDD12345-D/retest-audit" @audit, }`。库可在 JS 和 Wasm 使用，[消费示例](docs/命令参考.md)演示如何调用 `@audit.evaluate`。离线 CLI 使用 JS 和 Node.js，请从源码根目录运行。

从 0.1.0 升级时，注意 0.1.1 的批量关联检查和附评分报告的用量查询在配对不完整时会保留报告并退出 2。单次调用关联成功不代表整批完成。请检查评分报告的 `complete` 是否等于 `planned`。

下列示例从源码或解包后的模块根目录运行，使用 MoonBit `1.0.0-rc3+59b6157b9` 和 Node.js `24.21.0`，可离线执行。完整检查见[命令参考](docs/命令参考.md)和 [CI](https://github.com/DDD12345-D/retest-audit/actions/workflows/ci.yml)。

## 一条核准记录，为什么满分还有问题？

原文只记录了第 1 次复测，读数是 12 mm。答卷把它写成了等价的 1.2 cm，又多写了第 2 次复测。运行[最小示例](examples/extra_record/main.mbt)查看差异。

```sh
moon run --frozen --target js examples/extra_record
moon run --frozen --target wasm examples/extra_record
```

两个后端都应输出

```text
correct=1/1 unit_equivalent=1 extra_keys=1
EVIDENCE P1/Q1/1 | line=1 | P1 Q1 repeat 1: 12 mm
```

正确率的分母只含核准键。多写的一条记录单列在 `extra_keys`，交付时要同时核对这两项。第二行给出了第 1 次复测的核准依据。

## 准备比较两版提示词

先冻结试验、核准表和两版提示词，再导出各自的原文、提示和答卷契约。以下例子用一个独立试验模拟三次检查，依次为缺答、收到一份有效答卷和一份无效答卷、补全两份。导出和评分全程离线。

```sh
(
set -e
f=fixtures/blind
run=$(mktemp -d)
mkdir "$run/empty"
for file in splits.tsv quick-set.tsv plan.tsv source.txt reference.tsv prompt-a.txt prompt-b.txt; do
  cp "$f/$file" "$run/empty/"
done
moon run --frozen --target js cmd/audit -- --freeze-blind-set "$run/empty/splits.tsv" "$run/empty/quick-set.tsv" --require-empty-slots > "$run/freeze.json"
for variant in a b; do
  moon run --frozen --target js cmd/audit -- --export-blind-request "$run/empty/splits.tsv" "$run/empty/quick-set.tsv" "$run/freeze.json" trial-005 "$variant" > "$run/request-$variant.json"
done

review() (
  stage=$1 expected=$2 status=0
  moon run --frozen --target js cmd/audit -- --score-blind-set "$run/$stage/splits.tsv" "$run/$stage/quick-set.tsv" "$run/freeze.json" > "$run/$stage.report.json" || status=$?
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

| 阶段 | 保存的报告 | 预期 |
| --- | --- | --- |
| 缺答 | `empty.report.json` | 计划 1 项、4 个核准键，两版均缺答 |
| 部分完成 | `partial.report.json` | A 为 2/4，B 格式无效，整批差值为空 |
| 完成 | `complete.report.json` | A 为 2/4，B 为 4/4，整批差值为 +2 |

状态 2 表示配对尚未完整，标准输出仍有报告和缺答或无效的原因。状态 1 表示输入或冻结校验失败。更正答卷时，用新目录保存修订件与新报告。旧目录保留原始收到的字节和当时的报告，以便分别用同一冻结文件重放。转录侧只需对应的 `request-a.json` 或 `request-b.json`。

[命令参考](docs/命令参考.md)包括输入格式、旧样例、库消费、批量评分、证据回看、重放、配对差异和用量台账。终端可运行 `moon run --frozen --target js cmd/audit -- --help` 查看全部入口。

## 如何解读 107、108 的重放结果

[十二月原始档案与复现命令](docs/holdout-107-108/README.md)保留了两组合成原文和操作者留存的四份答卷。原实验使用 0.1.0（`26631a3`），可用 0.1.1 至 0.1.6 重放。两版提示词在 107 各答对 8/8，在 108 各答对 6/6。107 的两份答卷逐字节相同。两组平局不足以判断提示词优劣或推断生产环境准确率。

原档案中“独立留出”和“收答前人工核准”沿用当时的操作者记录，复核时请注意以下证据边界：

- **来源选择。** 本批只计入 [107 和 108 两个来源组](docs/holdout-107-108/splits.tsv)。101–106 用于开发或前期复核，未计分。每个同源组只选一个代表是入组规则。公开档案未包含早期六份原文及完整的候选筛选记录，无法据此独立核实是否存在改写、是否曾用于调试或提示中是否泄漏答案。
- **核准与时间。** 2026 年 12 月 16 日北京时间，操作者留存的对照表在 23:48:05 仍写“待本人核准”，[before.json](docs/holdout-107-108/before.json) 在 23:49:32 登记负责人确认，[audit.json](docs/holdout-107-108/audit.json) 记录首题于 23:50:37 发出。对照表未随源码发布。上述记录无签名或第三方时间认证，不能独立证明本人逐项核准或实际冻结顺序。
- **模型与用量。** 操作者记录选择了 `deepseek-flash`，精确后端版本未知。用量取自留存事件。公开材料没有服务端会话凭证或账单，不能独立核实生成过程或扣费。

在源码根目录运行 `node docs/holdout-107-108/verify.cjs --self-test`，可核对清单中的 49 项、四次调用及用量，并检查错误清单和用量偏差能否被拒绝。请另存可信的提交号或归档摘要，防止脚本和数据一起被替换。

## 开源对照

[MoonExtract 0.2.0（固定提交 706a56b9）](https://github.com/Atman-Angle/moonextract/tree/706a56b9fecc518d7ababa2463ec3145ea00512c) 采用 [Apache-2.0](https://github.com/Atman-Angle/moonextract/blob/706a56b9fecc518d7ababa2463ec3145ea00512c/LICENSE)。仅在仓库外调用其公开引擎，离线回放人工构造的数字引文。上游源码没有移植到本项目，运行本库和 CLI 均不依赖 MoonExtract。

在上面的合成错配案例中，八条数字引文都能定位且数值核验通过。再按零件、检验员、复测编号对账，仍有四条读数归错检验员。这项对照只说明该样例中数字与归属需要分别核对。
