@echo off
setlocal

:: ── 配置 ──────────────────────────────────────
set NIM=C:\Users\wwww\.nimble\bin\nim.exe
set ARGS=--path:src
set SRC=src
set TESTS=tests
set EX=examples

:: ── 检查 nim 是否存在 ──────────────────────────
if not exist "%NIM%" (
    echo [ERROR] 找不到 Nim 编译器: %NIM%
    echo         请修改 build.cmd 中的 NIM 路径
    exit /b 1
)

:: ── 子命令 ────────────────────────────────────
if "%1"==""        goto :all
if "%1"=="all"     goto :all
if "%1"=="test"    goto :test
if "%1"=="tests"   goto :test
if "%1"=="ex"      goto :examples
if "%1"=="example" goto :examples
if "%1"=="examples" goto :examples
if "%1"=="calc"    goto :calc
if "%1"=="clean"   goto :clean
if "%1"=="help"    goto :help
goto :help

:: ── 全部编译 ──────────────────────────────────
:all
echo ===== 编译测试 =====
"%NIM%" c %ARGS% -r %TESTS%\test_all.nim
if errorlevel 1 goto :fail
echo.
echo ===== 编译示例 =====
"%NIM%" c %ARGS% %EX%\demo.nim
if errorlevel 1 goto :fail
"%NIM%" c %ARGS% %EX%\advanced.nim
if errorlevel 1 goto :fail
"%NIM%" c %ARGS% %EX%\calc_hack.nim
if errorlevel 1 goto :fail
goto :ok

:: ── 只跑测试 ──────────────────────────────────
:test
"%NIM%" c %ARGS% -r %TESTS%\test_all.nim
goto :end

:: ── 编译示例 ──────────────────────────────────
:examples
"%NIM%" c %ARGS% %EX%\demo.nim
if errorlevel 1 goto :fail
"%NIM%" c %ARGS% %EX%\advanced.nim
if errorlevel 1 goto :fail
"%NIM%" c %ARGS% %EX%\calc_hack.nim
if errorlevel 1 goto :fail
goto :ok

:: ── 只编译 calc_hack ──────────────────────────
:calc
"%NIM%" c %ARGS% %EX%\calc_hack.nim
goto :end

:: ── 清理 ──────────────────────────────────────
:clean
echo 清理编译产物...
if exist %TESTS%\test_all.exe del %TESTS%\test_all.exe
if exist %EX%\demo.exe        del %EX%\demo.exe
if exist %EX%\advanced.exe    del %EX%\advanced.exe
if exist %EX%\calc_hack.exe   del %EX%\calc_hack.exe
if exist nimcache             rmdir /s /q nimcache
echo 清理完成
goto :end

:: ── 帮助 ──────────────────────────────────────
:help
echo.
echo   build.cmd          编译测试 + 所有示例
echo   build.cmd test     只编译并运行测试
echo   build.cmd examples 编译所有示例
echo   build.cmd calc     只编译 calc_hack
echo   build.cmd clean    清理编译产物
echo   build.cmd help     显示此帮助
echo.
goto :end

:: ── 结果 ──────────────────────────────────────
:ok
echo.
echo ===============================================
echo   全部编译成功
echo ===============================================
goto :end

:fail
echo.
echo ===============================================
echo   编译失败
echo ===============================================
exit /b 1

:end
endlocal
