# 多设备开发

## 首次在另一台设备配置

安装 Git 和与本项目一致的 Godot 版本（project.godot 当前标记为 4.7）。

```sh
git clone https://github.com/LLLighty/ChocoFactory.git
cd ChocoFactory
```

在 Godot 项目管理器中导入 project.godot，等待资源首次导入完成。
.godot 缓存和导出的游戏程序由各设备自行生成，无需同步。
请保留并提交 .uid 和 .import 文件，确保资源引用稳定。

## 每次切换设备

开始工作前，在工作区没有未提交修改时执行：

```sh
git pull --ff-only
```

结束工作后：

```sh
git status
git add .
git commit -m "描述本次修改"
git push
```

只有提交并推送成功，其他设备才能拉取到修改。GitHub 不会自动同步未提交文件。

## 两台设备同时修改

不同任务建议使用不同分支：

```sh
git switch -c feature/your-task
# 修改后提交
git add .
git commit -m "描述本次修改"
git push -u origin feature/your-task
```

在 GitHub 创建 Pull Request 合并后，各设备回到 main 并拉取更新。
尽量避免同时编辑同一个场景或二进制美术文件。
如果 main 的 pull --ff-only 提示分叉，先提交本地修改，再 git fetch origin 和 git merge origin/main，解决冲突并检查项目后推送。不要使用强制推送覆盖另一台设备的修改。
