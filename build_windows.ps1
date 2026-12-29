if (!$Env:INSTALLDIR) {
    Set-Item -Path "Env:INSTALLDIR" -Value "C:\Tcl-Tk"
    if (Test-Path -Path $Env:INSTALLDIR) {
	throw "INSTALLDIR $Env:INSTALLDIR already exists.  Please set Env:INSTALLDIR to a directory name that does not exist."
    }
}
if (! $Env:SSL_INSTALL_FOLDER) {
    Set-Item -Path "Env:SSL_INSTALL_FOLDER" -Value "C:\OpenSSL"
}
if (!(Test-Path -Path $Env:SSL_INSTALL_FOLDER)) {
    throw "SSL_INSTALL_FOLDER $Env:SSL_INSTALL_FOLDER does not exist.  An OpenSSL installation is necessecary for this build."
}

$varsFile = "build-vars.json"
if ($env:TCL_BUILD_DIR) {
    echo "Using Env:TCL_BUILD_DIR=$Env:TCL_BUILD_DIR"
} elseif (Test-Path -Path "$varsFile" -PathType Leaf) {
    echo "Loading build variables from $varsFile"
    if (-not (Test-Path $varsFile)) {
      throw "Build vars file not found: $varsFile"
    }
    $vars = Get-Content $varsFile | ConvertFrom-Json 
    foreach ($prop in $vars.PSObject.Properties) {
      echo "Setting $($prop.Name)=$($prop.Value)"
      Set-Item -Path "Env:$($prop.Name)" -Value $($prop.Value)
    }
}
echo "INSTALLDIR=$Env:INSTALLDIR"
echo "TCLSH=$Env:TCLSH"
echo "TCL_BUILD_DIR=$Env:TCL_BUILD_DIR"
echo "SSL_INSTALL_FOLDER=$Env:SSL_INSTALL_FOLDER"

function Do-Tcl-Tk {
    param(
      [string]$Target
    )
    try {
      echo "Building Tcl Target=`"$Target`""
      Push-Location $Env:TCL_BUILD_DIR\win
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally { Pop-Location }
    try {
      echo "Building Tk Target=`"$Target`""
      Push-Location $Env:TK_BUILD_DIR/win
      pwd
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR TCLDIR=..\..\$Env:TCL_BUILD_DIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally { Pop-Location }
}

function Do-Libraries {
    param(
      [string]$Target
    )
    # TDom
    try {
      echo "Building TDom Target=`"$Target`""
      Push-Location $Env:TDOM_BUILD_DIR/win
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR TCLDIR=..\..\$Env:TCL_BUILD_DIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally { Pop-Location }

    # TclTLS
    try {
      echo "Building TclTLS Target=`"$Target`""
      Push-Location $Env:TCLTLS_BUILD_DIR\win
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG SSL_INSTALL_FOLDER=$Env:SSL_INSTALL_FOLDER TCLDIR=..\..\$Env:TCL_BUILD_DIR INSTALLDIR=$Env:INSTALLDIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally { Pop-Location }

    # Tk-Img
    try {
      echo "Building Img Target=`"$Target`""
      Push-Location  $Env:IMG_BUILD_DIR/win
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR TCLDIR=..\..\$Env:TCL_BUILD_DIR TKDIR=..\..\$Env:TK_BUILD_DIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally { Pop-Location }

    # TkTable
    try {
      echo "Building TkTable Target=`"$Target`""
      Push-Location "$Env:TKTABLE_BUILD_DIR\win"
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR TCLDIR=..\..\$Env:TCL_BUILD_DIR TKDIR=..\..\$Env:TK_BUILD_DIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally {
        Pop-Location
    }

    # TclUDP
    try {
      echo "Building TclUDP Target=`"$Target`""
      Push-Location "$Env:TCLUDP_BUILD_DIR\win"
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR TCLDIR=..\..\$Env:TCL_BUILD_DIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally {
        Pop-Location
    }

    # TWAPI
    try {
      echo "Building TWAPI Target=`"$Target`""
      Push-Location "$Env:TWAPI_BUILD_DIR\win"
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally {
        Pop-Location
    }

    # TKTREECTRL
    try {
      echo "Building TkTreectrl Target=`"$Target`""
      Push-Location "$Env:TKTREECTRL_BUILD_DIR\win"
      &nmake -f makefile.vc $Target $Env:BUILD_CONFIG INSTALLDIR=$Env:INSTALLDIR TCLDIR=..\..\$Env:TCL_BUILD_DIR TKDIR=..\..\$Env:TK_BUILD_DIR
      if ($lastexitcode -ne 0) { throw "nmake exit code: $lastexitcode" }
    }
    finally {
        Pop-Location
    }
}

New-Item -Path $Env:INSTALLDIR -ItemType Directory -Force | Out-Null

if (Test-Path -Path $Env:INSTALLDIR -PathType Container) {
    Write-Host "$Env:INSTALLDIR Directory created successfully: $dirPath"
} else {
    throw "Failed to create directory: $dirPath"
}
          
# Tcl
dir
Do-Tcl-Tk ""
Do-Tcl-Tk "install"
Do-Libraries ""
Do-Libraries "install"

# Install Critcl
try {
  echo "Installing Critcl"
  Push-Location "$Env:CRITCL_BUILD_DIR"
  & $Env:TCLSH build.tcl install
  if ($lastexitcode -ne 0) { throw "Critcl installer exit code: $lastexitcode" }
}
finally { Pop-Location }

try {
  Push-Location "$Env:TCLLIB_BUILD_DIR"
  echo "Building tcllibc"
  & $Env:TCLSH ./sak.tcl critcl
  if ($lastexitcode -ne 0) { throw "tcllibc build exit code: $lastexitcode" }
  # sak.tcl catches Tcl errors from critcl and can still exit 0, so check for the DLL too
  if (!(Test-Path -Path "modules\tcllibc\*\tcllibc.dll")) { throw "tcllibc build did not produce tcllibc.dll" }

  echo "Installing tcllib"
  & $Env:TCLSH installer.tcl -no-gui -no-html -no-examples -pkgs -pkg-path $Env:INSTALLDIR/lib/$Env:TCLLIB_BUILD_DIR -no-apps -no-nroff -no-wait
  if ($lastexitcode -ne 0) { throw "tcllib installer exit code: $lastexitcode" }
}
finally { Pop-Location }

try {
  Push-Location "$Env:TKLIB_BUILD_DIR"

  echo "Installing tklib"
  & $Env:TCLSH installer.tcl -no-gui -no-html -no-examples -pkgs -pkg-path $Env:INSTALLDIR/lib/$Env:TKLIB_BUILD_DIR -no-apps -no-nroff -no-wait
  if ($lastexitcode -ne 0) { throw "tklib installer exit code: $lastexitcode" }

}
finally { Pop-Location }
