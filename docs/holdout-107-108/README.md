# 复测对账 · 独立留出试验 107–108

2026-12-16，DDD12345-D，retest-audit 0.1.0，提交 26631a3cbc8ad80cd8950ad5932039b28940ee8e。使用本地已构建的 JS CLI，产物 SHA-256 为 8446caa2df6fdc672ef71834341e711a591f70c795a0d332e3bf6535a9c35e92。

## 结果

两组计划均取得有效配对，四份首答均为可评分 JSON。缺答 0，格式无效 0，额外键 0。A 和 B 各 14/14，净差 0。两组都打平，无法据此判断哪版提示词更好。早期试验未计入本批分母。

|试验|A|B|复核要点|
|---|---|---|---|
|107|8/8|8/8|复测编号保留前导零，混合单位和归属正确。两答卷文本相同，核准及两份答卷的交互均方均为 0.045 mm²。|
|108|6/6|6/6|两版均识别 −3 um、1 条实测零和 1 条未测，未补填没有安排的组合。设计不完整，交互均方不可用。|

## 收答顺序与证据

两份备用合成材料分别保留 reserve-01、reserve-02 来源组。负责人收答前确认 14 条及未调试用途。101–108 原文去单个起始 BOM 和统一 CRLF 后摘要各异。文本检查不能排除改写。沿用 105、106 两版提示。北京时间 23:49:32 已记录冻结、空槽报告及请求摘要，23:50:37 发出第一题。before.json 和 audit.json 为本地时序记录，时间使用 UTC，未作第三方时间认证。

四个独立的 MoonBit 365 桌面会话通过网页版发送。每个会话一问一答，未发生工具调用。按发送正文匹配，*.sent.txt 比 *.request.json 少末尾一个 LF。凭据绑定导出的请求，实际用户消息另存。答卷逐字保存助手最终文本，与完成事件一致。未保存系统提示、思考内容或会话 ID。

模型选择 deepseek-flash，推理强度 high。平台未提供可核实的后端版本，声明为 unknown，两组版本一致性均为 insufficient_information。四次助手事件合计输入 85920、输出 2769 tokens，含上下文。详见 usage.tsv 和 audit.json，不能据此推断扣费。

## 离线复核

在本仓库根目录使用 MoonBit 1.0.0-rc1+3c0520448 和 Node.js 24.21.0。首条命令按本批原单位逐键复算、检查文件摘要并汇总用量，随后三条调用正式评分工具。

```powershell
$d='docs/holdout-107-108'
node "$d/verify.cjs"
moon run --frozen --target js cmd/audit -- --replay-blind-set "$d/splits.tsv" "$d/set.tsv" "$d/freeze.json" "$d/score-final.json"
moon run --frozen --target js cmd/audit -- --blind-usage "$d/splits.tsv" "$d/set.tsv" "$d/freeze.json" "$d/usage.tsv" "$d/score-final.json"
moon run --frozen --target js cmd/audit -- --check-blind-links "$d/splits.tsv" "$d/set.tsv" "$d/freeze.json" "$d/score-final.json" "$d/links.tsv" --model-declarations
```

## 申报项对照

|核对项|复核依据|
|---|---|
|库与示例|[0.1.0](https://mooncakes.io/docs/DDD12345-D/retest-audit@0.1.0) 独立安装记录中，JS 与 Wasm 均将 1.2 cm 和 12 mm 判为单位等价，返回第 1 行。基线共 46 次提交，[托管 CI](https://github.com/DDD12345-D/retest-audit/actions/runs/47089622607) 通过。|
|归属与统计|在源码根目录运行 `moon run --frozen --target js cmd/audit -- fixtures/main.txt fixtures/main-reference.tsv fixtures/swapped.tsv fixtures/correct.tsv`。合成答卷 A 错配在第 6–9 行，4/8，均方 8→32 mm²。B 只改变行序，8/8，均方保持 8 mm²。|
|调词与留出|开发样例 104-A 把称呼抄入检验员字段，两版提示随后都明确只取姓名。105–106 由 AI 先核对，负责人事后复核，单列为历史参考。107–108 为本次收答前人工核准的正式批次。|
|原始结果|[冻结清单](freeze.json) · [收答前空槽](empty.json) · [逐项评分](score-final.json) · [配对差异](diff.json) · [来源关联](coverage.json)|
|用量|[四次调用](usage.tsv)中 A 输入 42,954、输出 1,269，B 输入 42,966、输出 1,500。仅统计四份答卷，不含连接测试及验收复核。|
