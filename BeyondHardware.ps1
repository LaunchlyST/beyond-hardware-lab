param([ValidateSet('enable','disable','status','test','open','desktop')][string]$Mode='open')
$ErrorActionPreference='Stop'
$Root=$PSScriptRoot
$Profile=Join-Path $Root 'pc-profile.json'
$Report=Join-Path $Root 'hardware-report.json'
$script:Enabled=$false
if(Test-Path -LiteralPath $Profile){try{$script:Enabled=[bool](Get-Content -LiteralPath $Profile -Raw | ConvertFrom-Json).enabled}catch{}}
function Save-Profile { @{enabled=$script:Enabled}|ConvertTo-Json|Set-Content -LiteralPath $Profile -Encoding UTF8 }
switch($Mode){
 'enable' {$script:Enabled=$true; Save-Profile}
 'disable' {$script:Enabled=$false; Save-Profile}
 'status' {Write-Host ('Beyond mode: '+$(if($script:Enabled){'ENABLED'}else{'DISABLED'})); return}
}
function Read-Cim([string]$Class){ try { @(Get-CimInstance -ClassName $Class -ErrorAction Stop) } catch { @() } }
function Text-Value($Value){if($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)){'Not reported'}else{[string]$Value}}
function Size-Value($Bytes){if($null -eq $Bytes){'Not reported'}else{'{0:N2} GiB' -f ([double]$Bytes/1GB)}}
function New-ItemRow($Category,$Name,$Details){[pscustomobject]@{category=$Category;name=(Text-Value $Name);details=(Text-Value $Details)}}
function Get-Inventory {
 $rows=New-Object 'System.Collections.Generic.List[object]'
 foreach($x in (Read-Cim Win32_ComputerSystem)){ $rows.Add((New-ItemRow 'System' ($x.Manufacturer+' '+$x.Model) ('RAM '+(Size-Value $x.TotalPhysicalMemory)+' | '+$x.SystemType))) }
 foreach($x in (Read-Cim Win32_OperatingSystem)){ $rows.Add((New-ItemRow 'Windows' $x.Caption ('Build '+$x.BuildNumber+' | '+$x.OSArchitecture))) }
 foreach($x in (Read-Cim Win32_Processor)){ $rows.Add((New-ItemRow 'CPU' $x.Name ("$($x.NumberOfCores) cores / $($x.NumberOfLogicalProcessors) threads | $($x.MaxClockSpeed) MHz reported max"))) }
 foreach($x in (Read-Cim Win32_VideoController)){ $rows.Add((New-ItemRow 'GPU' $x.Name ("Driver $($x.DriverVersion) | $($x.CurrentHorizontalResolution) x $($x.CurrentVerticalResolution) | VRAM capacity not reliably exposed by WMI"))) }
 foreach($x in (Read-Cim Win32_PhysicalMemory)){ $rows.Add((New-ItemRow 'RAM module' ($x.Manufacturer+' '+([string]$x.PartNumber).Trim()) ((Size-Value $x.Capacity)+" | $($x.Speed) reported MHz | "+$x.DeviceLocator))) }
 foreach($x in (Read-Cim Win32_DiskDrive)){ $rows.Add((New-ItemRow 'Physical disk' $x.Model ((Size-Value $x.Size)+' | '+$x.InterfaceType+' | '+$x.MediaType))) }
 foreach($x in (Read-Cim Win32_LogicalDisk | Where-Object {$_.DriveType -eq 3})){ $rows.Add((New-ItemRow 'Volume' $x.DeviceID ((Size-Value $x.FreeSpace)+' free / '+(Size-Value $x.Size)+' | '+$x.FileSystem))) }
 foreach($x in (Read-Cim Win32_BaseBoard)){ $rows.Add((New-ItemRow 'Motherboard' ($x.Manufacturer+' '+$x.Product) 'Board detected')) }
 foreach($x in (Read-Cim Win32_BIOS)){ $rows.Add((New-ItemRow 'BIOS / firmware' $x.Manufacturer $x.SMBIOSBIOSVersion)) }
 foreach($x in (Read-Cim Win32_NetworkAdapter | Where-Object {$_.PhysicalAdapter -eq $true})){
  $connection=switch($x.NetConnectionStatus){0{'Disconnected'} 1{'Connecting'} 2{'Connected'} 3{'Disconnecting'} 4{'Hardware not present'} 5{'Disabled'} 6{'Hardware malfunction'} 7{'Media disconnected'} 8{'Authenticating'} 9{'Authentication succeeded'} 10{'Authentication failed'} 11{'Invalid address'} 12{'Credentials required'} default{'Status unavailable'}}
  # Windows may return INT64_MAX or UINT64_MAX for unknown speed. Do not display sentinel values.
  $speed='Link speed not reported'
  if($x.NetConnectionStatus -eq 2 -and $null -ne $x.Speed -and [double]$x.Speed -gt 0 -and [double]$x.Speed -lt 1e15){$speed=('Reported link speed: {0:N0} Mbps' -f ([double]$x.Speed/1e6))}
  $rows.Add((New-ItemRow 'Network' $x.Name ($connection+' | '+$speed)))
 }
 foreach($x in (Read-Cim Win32_SoundDevice)){ $rows.Add((New-ItemRow 'Audio' $x.Name $x.Status)) }
 foreach($x in (Read-Cim Win32_DesktopMonitor)){ $rows.Add((New-ItemRow 'Display' $x.Name $x.Status)) }
 foreach($x in (Read-Cim Win32_Battery)){ $rows.Add((New-ItemRow 'Battery' $x.Name ('Charge: '+$x.EstimatedChargeRemaining+'%'))) }
 foreach($x in (Read-Cim Win32_Fan)){ $rows.Add((New-ItemRow 'Cooling' $x.Name $x.Status)) }
 foreach($x in (Read-Cim Win32_USBController)){ $rows.Add((New-ItemRow 'USB controller' $x.Name $x.Status)) }
 foreach($x in (Read-Cim Win32_Keyboard)){ $rows.Add((New-ItemRow 'Keyboard' $x.Name $x.Status)) }
 foreach($x in (Read-Cim Win32_PointingDevice)){ $rows.Add((New-ItemRow 'Pointing device' $x.Name $x.Status)) }
 return $rows.ToArray()
}
function Get-Metrics {
 $cpu=@(Read-Cim Win32_Processor | Where-Object {$null -ne $_.LoadPercentage})
 $os=@(Read-Cim Win32_OperatingSystem | Select-Object -First 1)
 $eng=@(Read-Cim Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine | Where-Object {$null -ne $_.UtilizationPercentage})
 $gpuMem=@(Read-Cim Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory | Where-Object {$null -ne $_.DedicatedUsage})
 $d=@(Read-Cim Win32_LogicalDisk | Where-Object {$_.DriveType -eq 3 -and $_.Size})
 $total=($d|Measure-Object Size -Sum).Sum; $free=($d|Measure-Object FreeSpace -Sum).Sum
 $m=[ordered]@{cpuPercent=$null;ramPercent=$null;ramUsedBytes=$null;ramTotalBytes=$null;gpuPercent=$null;vramUsedBytes=$null;diskPercent=$null;diskFreeBytes=$null;diskTotalBytes=$null}
 if($cpu.Count){$m.cpuPercent=[math]::Round(($cpu|Measure-Object LoadPercentage -Average).Average,1)}
 if($os.Count -and $os[0].TotalVisibleMemorySize){$m.ramTotalBytes=[double]$os[0].TotalVisibleMemorySize*1024;$m.ramUsedBytes=$m.ramTotalBytes-([double]$os[0].FreePhysicalMemory*1024);$m.ramPercent=[math]::Round(100*$m.ramUsedBytes/$m.ramTotalBytes,1)}
 if($eng.Count){$m.gpuPercent=[math]::Round(($eng|Measure-Object UtilizationPercentage -Maximum).Maximum,1)}
 if($gpuMem.Count){$m.vramUsedBytes=[double](($gpuMem|Measure-Object DedicatedUsage -Sum).Sum)}
 if($total -gt 0){$m.diskTotalBytes=[double]$total;$m.diskFreeBytes=[double]$free;$m.diskPercent=[math]::Round(100*($total-$free)/$total,1)}
 return [pscustomobject]$m
}
function Export-Report($Path,$Inventory,$Metrics){
 [pscustomobject]@{schema='bhl-pc-report-v1';version='0.5.1';capturedAt=(Get-Date).ToString('o');enabled=$script:Enabled;inventory=@($Inventory);metrics=$Metrics}|ConvertTo-Json -Depth 5|Set-Content -LiteralPath $Path -Encoding UTF8
}
Write-Host 'Scanning PC hardware...'
$script:Inventory=@(Get-Inventory)
if($Mode -eq 'test'){
 $m=Get-Metrics
 $checks=[ordered]@{CPU=(@($script:Inventory|Where-Object category -eq 'CPU').Count -gt 0);RAM=($null -ne $m.ramTotalBytes);Storage=($null -ne $m.diskTotalBytes);Windows=(@($script:Inventory|Where-Object category -eq 'Windows').Count -gt 0);GPU=(@($script:Inventory|Where-Object category -eq 'GPU').Count -gt 0)}
 foreach($k in $checks.Keys){Write-Host ($k+': '+$(if($checks[$k]){'DETECTED'}else{'UNAVAILABLE'}))}
 Export-Report $Report $script:Inventory $m
 Write-Host "Report saved: $Report"
}

# Browser dashboard is the default. The optional desktop mode retains native tools.
if($Mode -ne 'desktop'){
 $dashboard=Join-Path $Root 'dist\index.html'
 $sampleFile=Join-Path $Root 'dist\hardware-report.js'
 if(-not (Test-Path -LiteralPath $dashboard)){throw 'Dashboard files missing. Extract the complete V0.5.1 ZIP.'}
 function Publish-Sample {
  $data=[pscustomobject]@{
   schema='bhl-pc-report-v1';version='0.5.1';capturedAt=(Get-Date).ToString('o')
   enabled=$script:Enabled;monitoring=($Mode -ne 'test' -and $script:Enabled);inventory=@($script:Inventory);metrics=(Get-Metrics)
  }
  $json=$data|ConvertTo-Json -Depth 5 -Compress
  $json=$json.Replace([string][char]0x2028,'\u2028').Replace([string][char]0x2029,'\u2029')
  $temp=$sampleFile+'.'+$PID+'.tmp'
  [IO.File]::WriteAllText($temp,('window.BHLReport='+$json+';'),[Text.UTF8Encoding]::new($false))
  if([IO.File]::Exists($sampleFile)){$backup=$sampleFile+'.'+$PID+'.bak';[IO.File]::Replace($temp,$sampleFile,$backup);Remove-Item -LiteralPath $backup -ErrorAction SilentlyContinue}else{[IO.File]::Move($temp,$sampleFile)}
  [IO.File]::WriteAllText($Report,$json,[Text.UTF8Encoding]::new($false))
 }
 try{$desk=[Environment]::GetFolderPath('Desktop');if($desk){$ws=New-Object -ComObject WScript.Shell;$lnk=$ws.CreateShortcut((Join-Path $desk 'Beyond Hardware Lab.lnk'));$lnk.TargetPath=Join-Path $Root 'Start-BeyondHardware.cmd';$lnk.WorkingDirectory=$Root;$lnk.Save()}}catch{}
 # One polling process per extracted installation. An existing monitor already serves the same dashboard.
 $key=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Root.ToUpperInvariant()))
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$hash=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)))).Replace('-','')}finally{$sha.Dispose()}
 $mutex=New-Object Threading.Mutex($false,('Local\BeyondHardware-'+$hash))
 $locked=$false
 try{
  try{$locked=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$locked=$true}
  if(-not $locked){Start-Process $dashboard;Write-Host 'Dashboard is already being monitored. The saved mode was updated.';return}
  Publish-Sample
  Start-Process $dashboard
  Write-Host "Browser dashboard: $dashboard"
  Write-Host "Hardware report: $Report"
  if($Mode -eq 'test' -or -not $script:Enabled){return}
  Write-Host 'Live browser monitoring is active. Keep this PowerShell window open. Ctrl+C stops sampling.'
  while($true){
   Start-Sleep -Seconds 5
   try{$script:Enabled=[bool](Get-Content -LiteralPath $Profile -Raw|ConvertFrom-Json).enabled}catch{$script:Enabled=$false}
   Publish-Sample
   if(-not $script:Enabled){break}
  }
 }finally{if($locked){$mutex.ReleaseMutex()};$mutex.Dispose()}
 return
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$form=New-Object Windows.Forms.Form
$form.Text='Beyond Hardware Lab 0.5.1 | Optional PC Tools'
$form.Size=New-Object Drawing.Size(1100,760)
$form.MinimumSize=New-Object Drawing.Size(800,580)
$form.StartPosition='CenterScreen'
$form.Font=New-Object Drawing.Font('Segoe UI',10)
$header=New-Object Windows.Forms.FlowLayoutPanel
$header.Dock='Top';$header.Height=76;$header.Padding=New-Object Windows.Forms.Padding(12);$header.WrapContents=$true
$form.Controls.Add($header)
$state=New-Object Windows.Forms.Label;$state.AutoSize=$true;$state.Margin=New-Object Windows.Forms.Padding(4,12,16,4);$header.Controls.Add($state)
function New-Button($Parent,$Text,$Action){$b=New-Object Windows.Forms.Button;$b.Text=$Text;$b.AutoSize=$true;$b.Height=34;$b.Padding=New-Object Windows.Forms.Padding(8,3,8,3);$b.Add_Click($Action);$Parent.Controls.Add($b);return $b}
$tabs=New-Object Windows.Forms.TabControl;$tabs.Dock='Fill';$form.Controls.Add($tabs);$tabs.BringToFront()
$overview=New-Object Windows.Forms.TabPage;$overview.Text='Live monitor';$tabs.TabPages.Add($overview)
$hardware=New-Object Windows.Forms.TabPage;$hardware.Text='Detected hardware';$tabs.TabPages.Add($hardware)
$tools=New-Object Windows.Forms.TabPage;$tools.Text='PC tools';$tabs.TabPages.Add($tools)
$readout=New-Object Windows.Forms.Label;$readout.Dock='Top';$readout.Height=62;$readout.Padding=New-Object Windows.Forms.Padding(16);$overview.Controls.Add($readout)
$metricsPanel=New-Object Windows.Forms.TableLayoutPanel;$metricsPanel.Dock='Fill';$metricsPanel.ColumnCount=2;$metricsPanel.RowCount=6;$metricsPanel.Padding=New-Object Windows.Forms.Padding(16)
[void]$metricsPanel.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle([Windows.Forms.SizeType]::Percent,40)))
[void]$metricsPanel.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle([Windows.Forms.SizeType]::Percent,60)))
$overview.Controls.Add($metricsPanel);$metricsPanel.BringToFront()
$metricLabels=@{};$bars=@{}
$i=0
foreach($key in @('CPU load','RAM used','GPU busiest engine','Dedicated GPU memory','Storage used','Last sample')){
 [void]$metricsPanel.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,(100/6))))
 $l=New-Object Windows.Forms.Label;$l.Text=$key;$l.Dock='Fill';$l.TextAlign='MiddleLeft';$metricsPanel.Controls.Add($l,0,$i)
 $p=New-Object Windows.Forms.Panel;$p.Dock='Fill'
 $v=New-Object Windows.Forms.Label;$v.Text='Not sampled';$v.Dock='Top';$v.Height=28;$p.Controls.Add($v);$metricLabels[$key]=$v
 if($key -in @('CPU load','RAM used','GPU busiest engine','Storage used')){$bar=New-Object Windows.Forms.ProgressBar;$bar.Dock='Bottom';$bar.Height=16;$p.Controls.Add($bar);$bars[$key]=$bar}
 $metricsPanel.Controls.Add($p,1,$i);$i++
}
$list=New-Object Windows.Forms.ListView;$list.Dock='Fill';$list.View='Details';$list.FullRowSelect=$true;$list.GridLines=$true
[void]$list.Columns.Add('Category',160);[void]$list.Columns.Add('Device',320);[void]$list.Columns.Add('Details',540);$hardware.Controls.Add($list)
function Render-Inventory{$list.BeginUpdate();$list.Items.Clear();foreach($row in $script:Inventory){$item=New-Object Windows.Forms.ListViewItem($row.category);[void]$item.SubItems.Add($row.name);[void]$item.SubItems.Add($row.details);[void]$list.Items.Add($item)};$list.EndUpdate()}
Render-Inventory
$toolsPanel=New-Object Windows.Forms.FlowLayoutPanel;$toolsPanel.Dock='Top';$toolsPanel.AutoSize=$true;$toolsPanel.Padding=New-Object Windows.Forms.Padding(10);$toolsPanel.WrapContents=$true;$tools.Controls.Add($toolsPanel)
$output=New-Object Windows.Forms.TextBox;$output.Multiline=$true;$output.ReadOnly=$true;$output.ScrollBars='Vertical';$output.Dock='Fill';$output.Text='Enable Beyond mode to use these actual Windows tools. No system settings are changed automatically.';$tools.Controls.Add($output);$output.BringToFront()
$script:ActionButtons=@()
$script:ActionButtons+=New-Button $toolsPanel 'Task Manager' {Start-Process taskmgr.exe}
$script:ActionButtons+=New-Button $toolsPanel 'Resource Monitor' {Start-Process resmon.exe}
$script:ActionButtons+=New-Button $toolsPanel 'Device Manager' {Start-Process devmgmt.msc}
$script:ActionButtons+=New-Button $toolsPanel 'Storage settings' {Start-Process 'ms-settings:storagesense'}
$script:ActionButtons+=New-Button $toolsPanel 'Power options' {Start-Process control.exe -ArgumentList '/name Microsoft.PowerOptions'}
$script:ActionButtons+=New-Button $toolsPanel 'CPU benchmark' {
 try{$sw=[Diagnostics.Stopwatch]::StartNew();$sum=0.0;$n=300000;for($j=1;$j -le $n;$j++){$sum+=[math]::Sqrt($j)};$sw.Stop();$output.Text=("Actual CPU + PowerShell workload: {0:N0} sqrt operations/sec. Elapsed {1:N2} s. Result {2:N2}. Single-thread test; not hardware TOPS." -f ($n/[math]::Max($sw.Elapsed.TotalSeconds,0.001)),$sw.Elapsed.TotalSeconds,$sum)}catch{$output.Text=$_.Exception.Message}
}
$script:ActionButtons+=New-Button $toolsPanel 'Disk benchmark' {
 $tmp=Join-Path ([IO.Path]::GetTempPath()) ('bhl-'+[guid]::NewGuid()+'.tmp')
 try{$data=New-Object byte[] (8MB);$rng=New-Object Random;$rng.NextBytes($data);$sw=[Diagnostics.Stopwatch]::StartNew();[IO.File]::WriteAllBytes($tmp,$data);$sw.Stop();$w=$sw.Elapsed.TotalSeconds;$sw.Restart();$read=[IO.File]::ReadAllBytes($tmp);$sw.Stop();$r=$sw.Elapsed.TotalSeconds;$output.Text=("8 MiB temporary file, Windows temp volume. Write {0:N1} MiB/s; read {1:N1} MiB/s. OS cache may affect results. Bytes read: {2}." -f (8/[math]::Max($w,0.000001)),(8/[math]::Max($r,0.000001)),$read.Length)}catch{$output.Text=$_.Exception.Message}finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue}}
}
$script:ActionButtons+=New-Button $toolsPanel 'Compress a file' {
 try{
  $open=New-Object Windows.Forms.OpenFileDialog;$open.Title='Choose one file to compress';$open.CheckFileExists=$true
  if($open.ShowDialog() -ne 'OK'){return}
  $source=$open.FileName
  $save=New-Object Windows.Forms.SaveFileDialog;$save.Filter='ZIP archive (*.zip)|*.zip';$save.FileName=([IO.Path]::GetFileName($source)+'.zip');$save.OverwritePrompt=$true
  if($save.ShowDialog() -ne 'OK'){return}
  if(Test-Path -LiteralPath $save.FileName){throw 'Choose a new ZIP filename. Existing files are not overwritten.'}
  Compress-Archive -LiteralPath $source -DestinationPath $save.FileName -CompressionLevel Optimal -ErrorAction Stop
  $a=(Get-Item -LiteralPath $source).Length;$b=(Get-Item -LiteralPath $save.FileName).Length
  $output.Text=("ZIP created: {0} | Original {1:N0} bytes | ZIP {2:N0} bytes. Original file is unchanged." -f $save.FileName,$a,$b)
 }catch{$output.Text=$_.Exception.Message}
}
$timer=New-Object Windows.Forms.Timer;$timer.Interval=5000
function Set-Metric($Key,$Value,$Suffix){if($null -eq $Value){$metricLabels[$Key].Text='Unavailable';if($bars.ContainsKey($Key)){$bars[$Key].Value=0}}else{$metricLabels[$Key].Text=([string]$Value)+$Suffix;if($bars.ContainsKey($Key)){$bars[$Key].Value=[int][math]::Max(0,[math]::Min(100,[double]$Value))}}}
function Refresh-Metrics {
 try{$script:Metrics=Get-Metrics;Set-Metric 'CPU load' $script:Metrics.cpuPercent '%';Set-Metric 'RAM used' $script:Metrics.ramPercent '%';Set-Metric 'GPU busiest engine' $script:Metrics.gpuPercent '%';Set-Metric 'Storage used' $script:Metrics.diskPercent '%';Set-Metric 'Dedicated GPU memory' $(if($null -ne $script:Metrics.vramUsedBytes){Size-Value $script:Metrics.vramUsedBytes}) '';$metricLabels['RAM used'].Text+=' | '+(Size-Value $script:Metrics.ramUsedBytes)+' / '+(Size-Value $script:Metrics.ramTotalBytes);$metricLabels['Storage used'].Text+=' | '+(Size-Value $script:Metrics.diskFreeBytes)+' free';$metricLabels['Last sample'].Text=(Get-Date -Format 'HH:mm:ss');$readout.Text='Actual Windows counters. GPU value is busiest reported engine, not total GPU load.'}catch{$readout.Text='Sample failed: '+$_.Exception.Message}
}
function Apply-Mode {
 $state.Text='Beyond mode: '+$(if($script:Enabled){'ENABLED'}else{'DISABLED'})
 foreach($b in $script:ActionButtons){$b.Enabled=$script:Enabled}
 if($script:Enabled){Refresh-Metrics;$timer.Start()}else{$timer.Stop();$readout.Text='Live monitoring paused. Enable to activate monitoring and PC tools.'}
}
$timer.Add_Tick({$timer.Stop();try{Refresh-Metrics}finally{if($script:Enabled){$timer.Start()}}})
[void](New-Button $header 'Enable' {$script:Enabled=$true;Save-Profile;Apply-Mode})
[void](New-Button $header 'Disable' {$script:Enabled=$false;Save-Profile;Apply-Mode})
[void](New-Button $header 'Rescan hardware' {$script:Inventory=@(Get-Inventory);Render-Inventory;if($script:Enabled){Refresh-Metrics}})
[void](New-Button $header 'Save report' {
 try{$dlg=New-Object Windows.Forms.SaveFileDialog;$dlg.Filter='JSON report (*.json)|*.json';$dlg.FileName='hardware-report.json';if($dlg.ShowDialog() -eq 'OK'){Export-Report $dlg.FileName $script:Inventory (Get-Metrics);[void][Windows.Forms.MessageBox]::Show('Report saved locally.','Beyond Hardware Lab')}}catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Save failed')}
})
$form.Add_Shown({Apply-Mode})
$form.Add_FormClosed({$timer.Stop();$timer.Dispose()})
try{$desk=[Environment]::GetFolderPath('Desktop');if($desk){$ws=New-Object -ComObject WScript.Shell;$lnk=$ws.CreateShortcut((Join-Path $desk 'Beyond Hardware Lab.lnk'));$lnk.TargetPath=Join-Path $Root 'Start-BeyondHardware.cmd';$lnk.WorkingDirectory=$Root;$lnk.Save()}}catch{}
[void]$form.ShowDialog()
