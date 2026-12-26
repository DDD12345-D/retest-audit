# 复测对账更新记录

## 0.1.2 维护版

- 审阅冻结输入时，零件号 1 不会匹配另一零件 P1。单位 mm 不匹配 mmx。完整 TSV 记录的等价换算仍会触发检查，近值、行内片段和自然语言提示仍须人工审阅。
- TSV 核准表、TSV 和 JSON 答卷均拒绝纯空白键。重放前发现旧输入含这类键时，保留原件并用原版本核查。
- 双答卷文本的 FIXED 和 REGRESSED、批量 JSON 的 fixed_keys 和 regressed_keys 改为只统计核准键。额外键变动分别使用 EXTRA_REMOVED、EXTRA_ADDED 和 extra_removed、extra_added。旧版下游如需计算全部问题键的变化，请合并对应两类列表。
- 仅有表头的用量台账会在报告中返回 EMPTY_USAGE_LEDGER 警告。退出码继续表示命令执行与配对状态，请另查调用覆盖。
- CELL_TOTAL_OUT_OF_RANGE 增加 cell_scope 字段。目标格标记四格差分的求和位置，不能单凭该坐标断定哪一行原始读数异常。

评分容差、交互均方计算和 107、108 原始档案保持不变。
