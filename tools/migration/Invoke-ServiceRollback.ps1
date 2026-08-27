param(
 [Parameter(Mandatory=$true)][string]$OriginalDev,[Parameter(Mandatory=$true)][string]$OriginalProd,[Parameter(Mandatory=$true)][string]$OriginalState,
 [Parameter(Mandatory=$true)][string]$TargetRoot,[Parameter(Mandatory=$true)][string]$BackupRoot,[Parameter(Mandatory=$true)][string[]]$TaskName,
 [switch]$Execute,[switch]$ApprovedDowntime,[switch]$Rehearsal
)
$ErrorActionPreference='Stop';Import-Module (Join-Path $PSScriptRoot 'MigrationToolkit.psm1') -Force
foreach($pair in @(@($OriginalDev,'OriginalDev'),@($OriginalProd,'OriginalProd'),@($OriginalState,'OriginalState'),@($TargetRoot,'TargetRoot'),@($BackupRoot,'BackupRoot'))){Set-Variable -Name $pair[1] -Value (Resolve-MigrationPath $pair[0] $pair[1])}
if(-not $Execute -or -not $ApprovedDowntime){Write-Output 'ROLLBACK_DRY_RUN=PASS';exit 0}
$targetDev=Join-Path $TargetRoot 'dev';$targetProd=Join-Path $TargetRoot 'prod';$targetState=Join-Path $TargetRoot 'state'
foreach($path in @($OriginalDev,$OriginalProd,$OriginalState)){if(Test-Path $path){throw "ORIGINAL_PATH_OCCUPIED=$path"}}
foreach($path in @($targetDev,$targetProd,$targetState,$BackupRoot)){if(-not(Test-Path $path)){throw "ROLLBACK_SOURCE_MISSING=$path"}}
Move-Item $targetState $OriginalState;git -C $targetDev worktree move $targetProd $OriginalProd;if($LASTEXITCODE){throw 'WORKTREE_ROLLBACK_FAILED'}
Move-Item $targetDev $OriginalDev;git -C $OriginalDev worktree repair $OriginalProd;if($LASTEXITCODE){throw 'WORKTREE_REPAIR_FAILED'}
$manifest=Import-Clixml (Join-Path $BackupRoot 'integrity.xml');foreach($entry in $manifest){Assert-FileHash (Join-Path $OriginalState $entry.Path) $entry.SHA256}
if(-not $Rehearsal){foreach($name in $TaskName){$xml=Join-Path $BackupRoot ($name+'.xml');if(-not(Test-Path $xml)){throw "TASK_BACKUP_MISSING=$name"};Register-ScheduledTask -TaskName $name -Xml (Get-Content $xml -Raw) -Force|Out-Null}}
Write-Output 'ROLLBACK=PASS'
