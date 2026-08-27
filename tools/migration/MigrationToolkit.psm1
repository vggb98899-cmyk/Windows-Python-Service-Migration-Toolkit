Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-MigrationPath {
    param([Parameter(Mandatory=$true)][AllowEmptyString()][string]$Path,[Parameter(Mandatory=$true)][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Path)) { throw "INVALID_PATH=$Name" }
    try { return [IO.Path]::GetFullPath($Path.Trim('"')) }
    catch { throw "INVALID_PATH=$Name" }
}

function Invoke-BoundedCommand {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [string[]]$Arguments=@(),
        [Parameter(Mandatory=$true)][string]$WorkingDirectory,
        [int]$TimeoutSeconds=30
    )
    $quotedArguments=@($Arguments|ForEach-Object{if($_ -match '[\s"]'){'"'+($_ -replace '"','\"')+'"'}else{$_}})
    $startInfo=New-Object Diagnostics.ProcessStartInfo
    $startInfo.FileName=$FilePath;$startInfo.Arguments=$quotedArguments -join ' ';$startInfo.WorkingDirectory=$WorkingDirectory
    $startInfo.UseShellExecute=$false;$startInfo.CreateNoWindow=$true;$startInfo.RedirectStandardOutput=$true;$startInfo.RedirectStandardError=$true
    $process=New-Object Diagnostics.Process;$process.StartInfo=$startInfo
    if(-not $process.Start()){throw "COMMAND_START_FAILED=$FilePath"}
    $stdoutTask=$process.StandardOutput.ReadToEndAsync();$stderrTask=$process.StandardError.ReadToEndAsync()
    if(-not $process.WaitForExit($TimeoutSeconds*1000)){try{$process.Kill()}catch{};throw "COMMAND_TIMEOUT=$FilePath"}
    $stdout=$stdoutTask.Result;$stderr=$stderrTask.Result
    $result=[pscustomobject]@{ExitCode=$process.ExitCode;StdOut=$stdout;StdErr=$stderr}
    if($result.ExitCode -ne 0){throw "COMMAND_FAILED=$FilePath;EXIT_CODE=$($result.ExitCode);STDOUT=$stdout;STDERR=$stderr"}
    return $result
}

function Get-ProcessSnapshot {
    param([int]$TimeoutSeconds=10)
    $job=Start-Job { Get-CimInstance Win32_Process | Select-Object ProcessId,ParentProcessId,Name,CommandLine,ExecutablePath }
    try {
        if (-not (Wait-Job $job -Timeout $TimeoutSeconds)) { throw "PROCESS_SNAPSHOT_TIMEOUT" }
        return @(Receive-Job $job)
    } finally { Remove-Job $job -Force -ErrorAction SilentlyContinue }
}

function Get-ProcessTree {
    param([object[]]$Snapshot,[int[]]$RootPid)
    $selected=New-Object System.Collections.Generic.List[object]
    $pending=New-Object System.Collections.Generic.Queue[int]
    foreach($pid in $RootPid){$pending.Enqueue($pid)}
    while($pending.Count){
        $pid=$pending.Dequeue(); $node=$Snapshot|Where-Object ProcessId -eq $pid|Select-Object -First 1
        if($null -eq $node -or $selected.ProcessId -contains $pid){continue}
        $selected.Add($node)
        foreach($child in $Snapshot|Where-Object ParentProcessId -eq $pid){$pending.Enqueue([int]$child.ProcessId)}
    }
    $ancestorPid=@($selected|ForEach-Object ParentProcessId)
    while($ancestorPid.Count){
        $next=@()
        foreach($pid in $ancestorPid){
            $node=$Snapshot|Where-Object ProcessId -eq $pid|Select-Object -First 1
            if($null -eq $node -or $selected.ProcessId -contains $pid){continue}
            $selected.Add($node);$next+=[int]$node.ParentProcessId
        }
        $ancestorPid=$next
    }
    return @($selected)
}

function Stop-ProcessTreeFailClosed {
    param([object[]]$Processes,[int]$TimeoutSeconds=30,[int]$QuietSeconds=2)
    $ordered=@($Processes|Sort-Object @{Expression={
        $depth=0;$cursor=$_
        while($Processes.ProcessId -contains $cursor.ParentProcessId){$depth++;$cursor=$Processes|Where-Object ProcessId -eq $cursor.ParentProcessId|Select-Object -First 1}
        $depth
    };Descending=$true})
    foreach($item in $ordered){
        $pid=[int]$item.ProcessId
        if(-not(Get-Process -Id $pid -ErrorAction SilentlyContinue)){Write-Output "PROCESS_ALREADY_EXITED=$pid";continue}
        try{Stop-Process -Id $pid -ErrorAction Stop}catch{if($_.FullyQualifiedErrorId -notmatch 'NoProcessFound'){throw}}
    }
    $deadline=(Get-Date).AddSeconds($TimeoutSeconds)
    do{$remaining=@($ordered|Where-Object{Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue});if(-not $remaining){break};Start-Sleep -Milliseconds 250}while((Get-Date)-lt $deadline)
    if($remaining){throw "PROCESS_TREE_REMAINS=$($remaining.ProcessId -join ',')"}
    Start-Sleep -Seconds $QuietSeconds
    if(@($ordered|Where-Object{Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue})){throw "PROCESS_TREE_RESPAWNED"}
}

function Test-RenameReadiness {
    param([Parameter(Mandatory=$true)][string]$Path,[int]$Attempts=3,[int]$DelayMilliseconds=500)
    $probe="$Path.rename-probe-$([guid]::NewGuid().ToString('N'))"
    for($attempt=1;$attempt -le $Attempts;$attempt++){
        try{Rename-Item -LiteralPath $Path -NewName (Split-Path $probe -Leaf);Rename-Item -LiteralPath $probe -NewName (Split-Path $Path -Leaf);return $true}
        catch{if((Test-Path $probe) -and -not(Test-Path $Path)){Rename-Item -LiteralPath $probe -NewName (Split-Path $Path -Leaf)};if($attempt -eq $Attempts){throw "PATH_NOT_MOVABLE=$Path"};Start-Sleep -Milliseconds $DelayMilliseconds}
    }
}

function Assert-FileHash {
    param([string]$Path,[string]$Expected)
    if((Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash -ne $Expected){throw "HASH_MISMATCH=$Path"}
}

function Assert-SqliteIntegrity {
    param([Parameter(Mandatory=$true)][string]$PythonExe,[Parameter(Mandatory=$true)][string]$Database,[Parameter(Mandatory=$true)][string]$WorkingDirectory)
    $code="import sqlite3,sys; c=sqlite3.connect('file:'+sys.argv[1].replace('\\','/')+'?mode=ro',uri=True); value=c.execute('PRAGMA integrity_check').fetchone()[0]; c.close(); print(value); raise SystemExit(0 if value == 'ok' else 4)"
    Invoke-BoundedCommand -FilePath $PythonExe -Arguments @('-c',$code,$Database) -WorkingDirectory $WorkingDirectory -TimeoutSeconds 30|Out-Null
}

Export-ModuleMember -Function Resolve-MigrationPath,Invoke-BoundedCommand,Get-ProcessSnapshot,Get-ProcessTree,Stop-ProcessTreeFailClosed,Test-RenameReadiness,Assert-FileHash,Assert-SqliteIntegrity
