# 复测对账

用 MoonBit 核对质检复测记录的转录答卷。准备原文和人工核准表，工具按零件、检验员和复测编号对账，指出错配及原文位置。下方快速上手使用合成样例。

[十二月验收报告与复现命令](docs/holdout-107-108/README.md)记录了两组合成原文和操作者留存的四份模型答卷。两版各答对 14/14，结果仅限这两组。

验收时同源改写归入同一来源组，只选一条代表参评，记录选择依据和排除理由。未选改写不计作独立试验。107、108 各代表一组，101–106 属开发和前期复核材料，不计入正式分母。自动检查不能证明来源未用于调试或提示没有泄漏答案。

从源码根目录运行 `node docs/holdout-107-108/verify.cjs --self-test`，可核对清单中的 49 项、四次调用及用量，并检查错误清单和用量偏差能否被拒绝。请另存可信的提交号或归档摘要，防止脚本和数据一起被替换。

项目的原创代码、文档和自创合成样例均采用 [MIT 许可证](LICENSE)。

## 安装和版本

本源码版本为 0.1.1。请先查阅 [Mooncakes 版本列表](https://mooncakes.io/docs/DDD12345-D/retest-audit)，确认 0.1.1 已上架后在消费项目的模块根目录执行以下命令。上架前可按命令参考使用本地工作区。

```sh
moon update
moon add DDD12345-D/retest-audit@0.1.1
```

在使用该库的 `moon.pkg` 中添加 `import { "DDD12345-D/retest-audit" @audit, }`。库可在 JS 和 Wasm 使用，[消费示例](docs/命令参考.md)演示如何调用 `@audit.evaluate`。离线 CLI 使用 JS 和 Node.js，请从源码根目录运行。

注册表 0.1.0 对应发布基线 `26631a3`。107、108 档案和后续盲测输入检查、退出码调整需使用相应源码。四次实测记录的模型选择为 deepseek-flash，精确后端版本未知。重放只能核对留存材料的一致性。

从 0.1.0 升级时，注意 0.1.1 的批量关联检查和附评分报告的用量查询在配对不完整时会保留报告并退出 2。单次调用关联成功不代表整批完成。请检查评分报告的 `complete` 是否等于 `planned`。

从源码或解包后的模块根目录运行。下列命令使用 Bash、MoonBit `1.0.0-rc1+3c0520448` 和 Node.js `24.21.0`，可离线执行。

## 已有一份转录，核对差异

```sh
moon run --frozen --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/swapped.tsv
```

八个读数都出现在答卷中，其中四条归到了错误的检验员。报告指向原文第 6–9 行，交互均方从核准表的 8 变为答卷的 32 mm²。完成对账的状态为 0，差异写在报告中。[预期输出](fixtures/swapped.expected.txt)

## 准备比较两版提示词

先冻结试验、核准表和两版提示词，再导出各自的原文、提示和答卷契约。以下例子用一个独立试验模拟三次检查，依次为缺答、收到一份有效答卷和一份无效答卷、补全两份。导出和评分全程离线。

```sh
f=fixtures/blind
run=$(mktemp -d)
mkdir "$run/empty"
cp "$f"/{splits.tsv,quick-set.tsv,plan.tsv,source.txt,reference.tsv,prompt-a.txt,prompt-b.txt} "$run/empty/"
moon run --frozen --target js cmd/audit -- --freeze-blind-set "$run/empty/splits.tsv" "$run/empty/quick-set.tsv" --require-empty-slots > "$run/freeze.json"
for variant in a b; do
  moon run --frozen --target js cmd/audit -- --export-blind-request "$run/empty/splits.tsv" "$run/empty/quick-set.tsv" "$run/freeze.json" trial-005 "$variant" > "$run/request-$variant.json"
done

review() {
  local stage=$1 expected=$2 status=0
  moon run --frozen --target js cmd/audit -- --score-blind-set "$run/$stage/splits.tsv" "$run/$stage/quick-set.tsv" "$run/freeze.json" > "$run/$stage.report.json" || status=$?
  test "$status" -eq "$expected"
}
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
```

| 阶段 | 保存的报告 | 预期 |
| --- | --- | --- |
| 缺答 | `empty.report.json` | 计划 1 项、4 个核准键，两版均缺答 |
| 部分完成 | `partial.report.json` | A 为 2/4，B 格式无效，整批差值为空 |
| 完成 | `complete.report.json` | A 为 2/4，B 为 4/4，整批差值为 +2 |

状态 2 表示配对尚未完整，标准输出仍有报告和缺答或无效的原因。状态 1 表示输入或冻结校验失败。更正答卷时，用新目录保存修订件与新报告。旧目录保留原始收到的字节和当时的报告，以便分别用同一冻结文件重放。转录侧只需对应的 `request-a.json` 或 `request-b.json`。

[命令参考](docs/命令参考.md)包括输入格式、旧样例、库消费、批量评分、证据回看、重放、配对差异和用量台账。终端可运行 `moon run --frozen --target js cmd/audit -- --help` 查看全部入口。
