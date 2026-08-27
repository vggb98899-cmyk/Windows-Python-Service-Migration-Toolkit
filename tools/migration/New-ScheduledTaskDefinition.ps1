param([Parameter(Mandatory=$true)][string]$TaskName,[Parameter(Mandatory=$true)][string]$Executable,[string]$Arguments,[Parameter(Mandatory=$true)][string]$WorkingDirectory,[Parameter(Mandatory=$true)][string]$RunAsUser,[ValidateSet('AtStartup','EveryFiveMinutes')][string]$Schedule='AtStartup',[switch]$DefinitionOnly)
$ErrorActionPreference='Stop'
foreach($path in @($Executable,$WorkingDirectory)){if(-not(Test-Path $path)){throw "TASK_PATH_MISSING=$path"}}
$definition=[pscustomobject]@{TaskName=$TaskName;Executable=[IO.Path]::GetFullPath($Executable);Arguments=$Arguments;WorkingDirectory=[IO.Path]::GetFullPath($WorkingDirectory);RunAsUser=$RunAsUser;LogonType='S4U';MultipleInstances='IgnoreNew';RestartCount=3;RestartInterval='PT1M';Schedule=$Schedule}
if($DefinitionOnly){$definition;return}
$principal=New-ScheduledTaskPrincipal -UserId $RunAsUser -LogonType S4U -RunLevel Limited
$action=New-ScheduledTaskAction -Execute $definition.Executable -Argument $Arguments -WorkingDirectory $definition.WorkingDirectory
$trigger=if($Schedule -eq 'AtStartup'){New-ScheduledTaskTrigger -AtStartup}else{New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)}
$settings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force|Out-Null
