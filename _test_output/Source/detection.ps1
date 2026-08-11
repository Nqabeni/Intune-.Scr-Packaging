$target64 = 'C:\Windows\System32\DemoSaver.src'
$target32 = 'C:\Windows\SysWOW64\DemoSaver.src'
if (Test-Path -LiteralPath $target64) { exit 0 }
if (Test-Path -LiteralPath $target32) { exit 0 }
exit 1
