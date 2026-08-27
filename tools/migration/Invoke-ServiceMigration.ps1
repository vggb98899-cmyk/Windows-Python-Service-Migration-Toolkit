param(
    [Parameter(Mandatory=$true)][AllowEmptyString()][string]$SourceDev,
    [Parameter(Mandatory=$true)][AllowEmptyString()][string]$SourceProd,
    [Parameter(Mandatory=$true)][AllowEmptyString()][string]$SourceState,
    [Parameter(Mandatory=$true)][AllowEmptyString()][string]$TargetRoot,
    [Parameter(Mandatory=$true)][string]$PythonExe,
    [Parameter(Mandatory=$true)][string]$RunAsUser,
    [Parameter(Mandatory=$true)][string]$WorkerCommandPattern,
    [Parameter(Mandatory=$true)][string[]]$TaskName,
    [string[]]$DatabaseRelativePath=@(),
    [string]$EnvironmentRelativePath='config\.env',
    [switch]$RequireProtectedEnvironmentAcl,
    [switch]$Execute,[switch]$ApprovedDowntime,[switch]$Rehearsal
)
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'MigrationToolkit.psm1') -Force
$SourceDev=Resolve-MigrationPath $SourceDev SourceDev;$SourceProd=Resolve-MigrationPath $SourceProd SourceProd;$SourceState=Resolve-MigrationPath $SourceState SourceState;$TargetRoot=Resolve-MigrationPath $TargetRoot TargetRoot
$targetDev=Join-Path $TargetRoot 'dev';$targetProd=Join-Path $TargetRoot 'prod';$targetState=Join-Path $TargetRoot 'state'
Write-Output '[01] PREFLIGHT'
foreach($path in @($SourceDev,$SourceProd,$SourceState,$PythonExe)){if(-not(Test-Path -LiteralPath $path)){throw "REQUIRED_PATH_MISSING=$path"}}
foreach($path in @($targetDev,$targetProd,$targetState)){if(Test-Path $path){throw "TARGET_EXISTS=$path"}}
if(-not $Execute -or -not $ApprovedDowntime){Write-Output 'DRY_RUN=PASS';exit 0}
if(-not $Rehearsal){$principal=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent());if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'ADMIN_REQUIRED'}}
Write-Output '[02] BACKUP METADATA'
New-Item -ItemType Directory -Path $TargetRoot -Force|Out-Null
$backup=Join-Path $TargetRoot ('migration-backup-'+(Get-Date -Format 'yyyyMMdd-HHmmss'));New-Item -ItemType Directory $backup|Out-Null
$manifest=@()
foreach($relative in $DatabaseRelativePath){$path=Join-Path $SourceState $relative;if(-not(Test-Path $path)){throw "DATABASE_MISSING=$relative"};Assert-SqliteIntegrity $PythonExe $path $SourceDev;$hash=(Get-FileHash -Algorithm SHA256 $path).Hash;$manifest+=[pscustomobject]@{Path=$relative;SHA256=$hash;Kind='sqlite'}}
$envPath=Join-Path $SourceState $EnvironmentRelativePath;if(Test-Path $envPath){if($RequireProtectedEnvironmentAcl -and -not(Get-Acl $envPath).AreAccessRulesProtected){throw 'ENV_ACL_INHERITANCE_ENABLED'};$manifest+=[pscustomobject]@{Path=$EnvironmentRelativePath;SHA256=(Get-FileHash -Algorithm SHA256 $envPath).Hash;Kind='environment'}}
$manifest|Export-Clixml (Join-Path $backup 'integrity.xml')
if(-not $Rehearsal){foreach($name in $TaskName){Export-ScheduledTask $name|Set-Content (Join-Path $backup ($name+'.xml')) -Encoding Unicode;Disable-ScheduledTask $name|Out-Null}}
Write-Output '[03] STOP PROCESS TREE'
$snapshot=Get-ProcessSnapshot -TimeoutSeconds 10;$roots=@($snapshot|Where-Object{$_.CommandLine -match $WorkerCommandPattern}|ForEach-Object ProcessId);$tree=Get-ProcessTree $snapshot $roots;Stop-ProcessTreeFailClosed $tree -TimeoutSeconds 30 -QuietSeconds 2
Write-Output '[04] MOVE READINESS'
Test-RenameReadiness $SourceDev|Out-Null;Test-RenameReadiness $SourceProd|Out-Null
Write-Output '[05] MOVE DIRECTORIES'
git -C $SourceDev worktree move $SourceProd $targetProd;if($LASTEXITCODE){throw 'WORKTREE_MOVE_FAILED'}
Move-Item $SourceDev $targetDev;git -C $targetDev worktree repair $targetProd;if($LASTEXITCODE){throw 'WORKTREE_REPAIR_FAILED'}
Move-Item $SourceState $targetState
Write-Output '[06] INTEGRITY'
foreach($entry in $manifest){$path=Join-Path $targetState $entry.Path;Assert-FileHash $path $entry.SHA256;if($entry.Kind -eq 'sqlite'){Assert-SqliteIntegrity $PythonExe $path $targetDev}}
Write-Output '[07] COMPLETE'
Write-Output "BACKUP_ROOT=$backup"
