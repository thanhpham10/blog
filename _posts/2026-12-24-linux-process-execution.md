---
title: "Linux Process Execution"
date: 2026-12-24
categories: [gg]
tags: [note, linux, pwn-college, process]
domain: "Linux"
topic: "Program Interaction / Process Lifecycle"
source: "https://www.youtube.com/watch?v=Vtb5wIlthRg"
status: learning
---

![Pasted image 20260802214920](/assets/img/posts/linux-process-execution/pasted-image-20260802214920.png)
# Linux Process Execution

> **Tóm tắt 1 câu**
>
> Linux tạo và chạy một chương trình mới bằng cách tách làm 2 bước riêng biệt: **`fork()`** để nhân bản tiến trình hiện tại, rồi **`execve()`** để nạp chương trình mới vào tiến trình con (giữ nguyên PID), kết hợp **`wait()`** và **`exit()`** để đồng bộ.
{: .prompt-info }

- **Video nguồn:** [pwn.college - Program Interaction - Linux Process Execution](https://www.youtube.com/watch?v=Vtb5wIlthRg)

---

## 1. Kiến thức cốt lõi

Unix/Linux không dùng một lệnh "spawn" duy nhất mà tách vòng đời tiến trình thành 4 system call chính:

| System call | Chức năng | Giá trị trả về / Lưu ý |
| :--- | :--- | :--- |
| **`fork()`** | Nhân bản tiến trình cha thành tiến trình con gần như giống hệt | Ở **con**: trả về `0`<br>Ở **cha**: trả về **PID của con**<br>Lỗi: trả về `< 0` |
| **`execve()`** *(họ `exec`)* | Thay thế toàn bộ vùng nhớ (text, data, heap, stack) của tiến trình hiện tại bằng binary mới | **PID không đổi**.<br>Nếu thành công thì **không bao giờ return**.<br>Return `-1` nghĩa là lỗi. |
| **`wait()` / `waitpid()`** | Tiến trình cha tạm dừng chờ tiến trình con kết thúc và thu dọn trạng thái | Tránh tạo **zombie process** và tránh race condition |
| **`exit()`** | Kết thúc tiến trình, giải phóng tài nguyên và trả mã thoát (exit code) cho cha | vd: `exit(0)` (thành công), `exit(1)` (lỗi) |

### Sơ đồ vòng đời tiến trình (Unix Process Model)

```mermaid
flowchart TD
    P["Parent Process"] --> F["fork()"]
    F -->|"return child PID"| ParentCont["Parent: waitpid(pid, &status, 0)"]
    F -->|"return 0"| Child["Child Process (bản sao)"]
    Child --> FD["(Tùy chọn) pipe() / dup2() chuyển hướng FD"]
    FD --> E["execve(path, argv, envp)"]
    E --> NewProg["Chạy binary mới (giữ nguyên PID)"]
    NewProg --> X["exit(code)"]
    X --> ParentCont
    ParentCont --> Done["Thu dọn trạng thái, cha chạy tiếp"]
```

---

## 2. Ví dụ thực tế (C & Python)

### C — Template chuẩn `fork` + `execve` + `waitpid`

```c
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/wait.h>

int main(void) {
    pid_t pid = fork();

    if (pid < 0) {
        perror("fork failed");
        return 1;
    } else if (pid == 0) {
        // Tiến trình CON
        char *args[] = {"/challenge/binary", "arg1", NULL};
        char *envp[] = {NULL};

        execve(args[0], args, envp);

        // Chỉ chạy tới đây nếu execve lỗi
        perror("execve failed");
        exit(1);
    } else {
        // Tiến trình CHA
        int status = 0;
        waitpid(pid, &status, 0);
    }

    return 0;
}
```

### Python (`subprocess` / `pwntools`)
- Khi tương tác với binary trong các bài CTF / `pwn.college`, `subprocess.Popen(...)` hoặc `pwntools` (`process(...)`) đều tự bọc sẵn `fork()`, `pipe()`, `dup2()`, `execve()` và `wait()` ở tầng dưới.

---

## 3. Lỗi hay gặp & Lưu ý (Gotchas)

> **Lưu ý quan trọng**
>
> - **`argv` và `envp` phải kết thúc bằng `NULL`** khi gọi `execve()`, nếu không dễ lỗi hoặc hành vi không xác định.  
> - **`argv[0]`** theo quy ước là tên/đường dẫn chương trình thực thi (tuy nhiên kernel cho phép truyền giá trị tùy ý — nhiều bài CTF kiểm tra `argv[0]`).  
> - **Luôn gọi `wait()` / `waitpid()`** ở tiến trình cha để tránh treo/rò rỉ zombie process và tránh cha kết thúc trước khi con kịp xử lý.  
> - **Chuyển hướng I/O (`pipe()`, `dup2()`)** phải làm **sau `fork()` và trước `execve()`** trong tiến trình con.  
> - File descriptor (FD) đã mở thường được **kế thừa** qua `fork()` và `execve()` (trừ khi có cờ `O_CLOEXEC`).
{: .prompt-warning }

---

## 4. Tự kiểm tra (Active Recall)

<details markdown="1">
<summary>`fork()` trả về giá trị gì ở tiến trình cha và tiến trình con?</summary>

- Ở **con**: `0`
- Ở **cha**: `PID` của tiến trình con (số dương)
- Khi lỗi: `< 0`

</details>

<details markdown="1">
<summary>Khi gọi `execve()` thành công, PID của tiến trình có thay đổi không?</summary>

**Không.** `execve()` chỉ ghi đè vùng nhớ (code/data/heap/stack) bằng chương trình mới; PID giữ nguyên.

</details>

<details markdown="1">
<summary>Tại sao tiến trình cha cần gọi `wait()` hoặc `waitpid()`?</summary>

Để chờ tiến trình con chạy xong, nhận exit status và thu dọn tiến trình con (tránh **zombie process**).

</details>

<details markdown="1">
<summary>Nếu cần nối pipe/chuyển hướng stdin/stdout cho chương trình mới, ta gọi `dup2()` vào lúc nào?</summary>

**Sau `fork()` và trước `execve()`** (trong nhánh tiến trình con).

</details>

---

## 5. Liên kết & Nguồn học

- **Liên quan:** linux notes
- **Module gốc:** pwn.college — *Program Interaction*
- **Video:** [Linux Process Execution (YouTube)](https://www.youtube.com/watch?v=Vtb5wIlthRg)
