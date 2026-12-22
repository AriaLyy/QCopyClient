Get-CimInstance Win32_Process -Filter "name='flutter_tester.exe' or name='dartvm.exe' or name='dart.exe'" |
  ForEach-Object {
    $cmd = [string]$_.CommandLine
    if ($cmd.Length -gt 170) { $cmd = $cmd.Substring(0,170) }
    '{0} pid={1} ppid={2} started={3}' -f $_.Name, $_.ProcessId, $_.ParentProcessId, $_.CreationDate.ToString('HH:mm:ss')
    '    ' + $cmd
  }
