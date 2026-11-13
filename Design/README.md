# JSONScope 设计资料

- [交互方案](interaction-spec.html)：原型阶段的界面、编辑、路径复制及状态设计记录；其中“待实施”描述保留为当时的设计背景，当前 App 功能以项目根目录 README 为准。
- [交互原型](jsonscope-experience.html)：使用合成 JSON 的双栏阅读与原位编辑演示。可在浏览器中打开；文件、保存和图片操作是流程演示。
- `prototype.test.cjs`：验证默认展开、双击编辑、草稿、路径复制、撤销重做、搜索和粘贴交互。

在仓库根目录安装开发依赖后运行：

```sh
npm run test:design
```

原型与原生 App 是独立实现。正式 App 使用 Swift / AppKit 和本地 WebKit 预览；原型不参与 App 构建。
