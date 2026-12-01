# 复测对账

用 MoonBit 核对质检复测记录的转录答卷。库按零件、检验员、重复编号对齐，CLI 输出差异和核准记录对应的原文行。样例全部为合成文字，答卷均为手工构造。

## 离线复跑

需要 MoonBit `1.0.0-rc1+3c0520448` 和 Node.js。库和 CLI 没有注册表依赖，测试不调用模型。JS CLI 使用 Node 读 UTF-8 文件。

```sh
moonc -v
moon check --deny-warn --target js
moon build --target js
moon test --deny-warn --target js
moon test --deny-warn --target wasm
moon run --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/correct.tsv
moon run --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/swapped.tsv
moon run --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/converted.tsv
moon run --target js cmd/audit -- fixtures/incomplete.txt fixtures/incomplete-reference.tsv fixtures/missing.tsv
```

| 答卷 | 预期 |
|---|---|
| correct | 故意打乱行序，0 差异，交互均方 8 → 8 |
| swapped | 四个键不符，见原文第 6–9 行，交互均方 8 → 32 |
| converted | 8 项等价单位，0 差异，交互均方 8 → 8 |
| missing | 漏行、重复键、未测填零各一项，交互均方不可比 |

每份 `*.expected.txt` 保存完整输出。CLI 成功读入且完成核对时以状态 0 退出，差异从报告读取。输入无效会报错。

## 输入与统计范围

- 核准 TSV 列依次为 `part operator repeat value unit source_line`，候选表省略 `source_line`。原文行号从 1 开始，含标题行。表头和列用制表符分隔。键是非空文本，区分大小写，禁止 `/` 与 `|`。原文与核准表由使用者核准，程序检查行号可引用并回显原文。
- 读数支持有限实数或 `未测`。约定长度单位仅为 `mm`、`cm`、`um`，先换算成 mm，使用绝对容差 1e-9 mm。重复键单独计为错误，重复时不选一个候选值作比较。差异由核准键与数值确定，单看差值无法推断错配原因。
- 均方仅比较同一组键下完整平衡的有效测量。至少两个零件、两名检验员，每格有相同的重复编号集合且至少两次测量，单位统一为 mm。它是两因素交互均方，未提供完整量具 R&R 报告。
- 独立参考对 2×2×2 情形使用四格均值对比 `(m11 - m12 - m21 + m22)^2 / 2`。主例两表均值为 `10,12,16,22` 和 `10,12,22,16`，得 8、32。旧量具调研的 A/B 保存在独立 TSV 中，均值分别为 `10,12,16,22` 和 `9,13,17,21`，得 8、0。
