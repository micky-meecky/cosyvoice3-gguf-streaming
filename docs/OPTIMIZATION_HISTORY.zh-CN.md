# 从 RTF 2.3 到约 0.5：CosyVoice3 Windows CUDA 优化记录

本文记录一个不修改模型权重的 CosyVoice3 C++/GGUF 推理优化过程。目标不是双向语音对话，而是让单句在模型仍生成后续内容时，就开始交付稳定的 24 kHz PCM，同时保持尾字完整并把吞吐恢复到实时以内。

运行时基线为 CrispASR `v0.8.25`，commit
`6e5bf7ff1de640617726c93a017fd7df855874c4`。

## 结果

TTFA（Time to First Audio）表示请求开始到客户端收到第一段非静音 PCM
的时间；RTF 表示总生成耗时除以成品音频时长。

| 音色路径 | 早期状态 | 当前观测 |
| --- | --- | --- |
| 内置音色 | 未按当前 TTFA 口径单独留存 | TTFA 约 `2.3 s`，最佳 RTF 曾进入 `0.4x` |
| 自定义 GGUF 音色 | TTFA 超过 `25 s`，RTF 约 `2.3` | TTFA 约 `3–5 s`，RTF 约 `0.5–0.6` |

以自定义音色计算，生成 10 秒音频由约 23 秒缩短到约 5–6 秒，吞吐约为早期基线的 3.8–4.6 倍。实测推理阶段模型相关显存约 2.1 GB；Flow 的 GPU 缓存上限设为 1 GB，并不在启动时整块预分配。

这些数字来自一台较早的 6 GB Windows CUDA 设备，只代表该环境中的观测。

## 路线一：提示状态只准备一次

可复用音色不仅是 speaker embedding，还包括 speech token、reference
mel、正确协议边界的 prompt text。早期路径每句都重新读取参考 WAV、解码和提取特征；后来改为创建一次 GGUF 音色包，再通过受控 reload 接口把它加载到运行时，后续句子只引用音色名。

## 路线二：修复 Unicode 句界和尾段提交

旧逻辑偏向英文标点后跟空格的形式，连续中文 `。！？` 容易合并成长请求，最后的剩余文本也可能没有及时提交。修复直接支持中文句末标点，同时保留英文小数与词内标点保护，并在输入结束时无条件提交尾段。实现没有针对测试短语、页面或标题做特判。

## 路线三：模型内部句内 PCM

AR speech token 达到第一个 hop 并具备 Flow look-ahead 后，运行时渲染稳定前缀，HiFT 产生 PCM，HTTP 层立即转发新增后缀。第一版为了先证明连续性，每次回调都重算完整 Flow/HiFT 前缀，因此 TTFA 下降了，但 RTF 一度升到约 `0.9–1.5`。

## 路线四：Flow DiT 静态块 K/V cache

该模型一个稳定 Flow 块为 25 个 speech token，也就是 50 个 mel 帧。完成块在后续 append 中不会改变，因此可以保存六次 Euler、22 层 DiT、K/V、两个 CFG 分支的 F16 状态。新帧只计算新增部分，同时保留全局 RoPE、历史注意力 mask 和位置卷积需要的 60 帧左上下文。

理论上每个缓存 mel 帧约占：

```text
6 × 22 × 2 × 2 × 1024 × 2 bytes
= 1,081,344 bytes
≈ 1.03125 MiB
```

host-F16 版本已经消除了主要的 Flow 重算，但每一轮仍需通过 PCIe 传输和同步。

## 路线五：1 GB GPU-first、host fallback

最终版本按 append 块保留原生 CUDA 张量。完整块能装入剩余预算时放在显存；第一次超限或分配失败后，后续块回退到 host F16，已经在显存里的前缀继续复用。最终 append 不缓存，因为不会再被下一次 Flow 调用读取。缓存只活在当前句子中，完成、取消或失败都会释放。

当前推荐调度：

```text
CRISPASR_COSYVOICE3_STREAM_HOP_TOKENS=75
CRISPASR_COSYVOICE3_STREAM_SECOND_HOP_TOKENS=100
CRISPASR_COSYVOICE3_STREAM_MAX_HOP_TOKENS=400
CRISPASR_COSYVOICE3_STREAM_HOP_GROWTH=4
CRISPASR_COSYVOICE3_FLOW_STREAM_CACHE=1
CRISPASR_COSYVOICE3_FLOW_GPU_CACHE_MB=1024
```

小的早期 hop 更快开始出声，但会增加 Flow/HiFT 调用次数；后续 hop 快速增长可以让 RTF 回落。1 GB 是当前设备上的折中，不是所有显卡的固定最佳值。

## 修改了什么，没有修改什么

补丁改变了 inference graph、callback scheduling 和 state management：历史 K/V 变成推理输入，新帧沿用全局位置和因果上下文，只计算新增区间。模型权重、网络层数、隐藏维度和训练结构没有改变，也没有重新训练、微调、剪枝、蒸馏或重新量化。准确表述是“推理执行路径增量化”，不是“修改模型架构”。

## 仍然存在的边界

- 这是句内模型级流式，不是双向对话；
- HiFT 仍会重算累计 mel 前缀；
- 很短的句子可能在首个流式阈值前就已经完成；
- 长句仍应有应用层资源边界；
- F16 K/V 复用可能产生小幅数值漂移，验收应关注完整性、连续性与音色，而不是 PCM 字节完全相等。

五个可重放补丁（其中一个用于加固上游音色转换器）、构建脚本和测试方法均在本仓库中，模型、私有音色、参考录音和业务应用代码不在公开范围内。
