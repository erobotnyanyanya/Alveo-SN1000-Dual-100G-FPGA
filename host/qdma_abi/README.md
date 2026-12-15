# Windows QDMA · Offline ABI tests

Run both commands from this directory in a Windows shell with Visual Studio C++ x64 build tools installed.

~~~powershell
.\test.cmd
.\test_ring.cmd
~~~

第一项用 C17 编译描述符编解码、RSS 和端口映射测试，随后执行合成数据示例。第二项检查收发环回绕、写回和所有权转换。生成文件放在 out 目录。测试只操作内存，无需板卡或内核驱动。

复测覆盖 32,768 个 RSS 用例、512 个队列号和 210,000 对收发操作。示例来自早期双 PF 方案，D8 则有两个独立端点，每个端点只有 PF0。请勿沿用示例中的寄存器映射操作 D8。
