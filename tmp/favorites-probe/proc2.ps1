foreach ($id in 7116, 4416) {
  $p = Get-CimInstance Win32_Process -Filter "ProcessId=$id"
  if ($p) {
    $cmd = [string]$p.CommandLine
    if ($cmd.Length -gt 200) { $cmd = $cmd.Substring(0,200) }
    '{0} pid={1} ppid={2} started={3}' -f $p.Name, $p.ProcessId, $p.ParentProcessId, $p.CreationDate.ToString('HH:mm:ss')
    '    ' + $cmd
  } else {
    "pid=$id : no such process (parent is gone)"
  }
}
