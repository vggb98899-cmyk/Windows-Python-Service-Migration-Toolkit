param([Parameter(Mandatory=$true)][string]$DevRoot,[Parameter(Mandatory=$true)][string]$ProdRoot,[Parameter(Mandatory=$true)][string]$PythonExe,[string]$Wheelhouse)
$ErrorActionPreference='Stop';$env:PIP_DISABLE_PIP_VERSION_CHECK='1'
foreach($root in @($DevRoot,$ProdRoot)){
 $requirements=Join-Path $root 'requirements.txt';if(-not(Test-Path $requirements)){throw "REQUIREMENTS_MISSING=$root"}
 $venv=Join-Path $root '.venv';if(Test-Path $venv){throw "VENV_EXISTS=$venv"}
 & $PythonExe -m venv $venv;if($LASTEXITCODE){throw "VENV_CREATE_FAILED=$venv"}
 $python=Join-Path $venv 'Scripts\python.exe';$args=@('-m','pip','install','--disable-pip-version-check','--no-input','-r',$requirements)
 if($Wheelhouse){$args+=@('--no-index','--find-links',$Wheelhouse)};& $python @args;if($LASTEXITCODE){throw "DEPENDENCY_INSTALL_FAILED=$venv"}
 & $python -m pip check;if($LASTEXITCODE){throw "PIP_CHECK_FAILED=$venv"}
}
