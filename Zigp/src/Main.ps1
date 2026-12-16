# ==============================================================================
# TRO LY ZIGP BETA-0.0.1 - MULTI-INSTANCE & AUTOMATION SUITE (ENTRY POINT)
# ==============================================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
} catch {}
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:LastUiExMsg = ""
$script:LastUiExUtc = [DateTime]::MinValue
$script:RecordUnhandledUiError = {
    param([Exception]$ex, [string]$srcTag)
    if ($null -eq $ex) { return }
    $msg = ($ex.Message -replace '\r?\n', ' ').Trim()
    $nowU = [DateTime]::UtcNow
    if ($msg -eq $script:LastUiExMsg -and ($nowU - $script:LastUiExUtc).TotalSeconds -lt 10.0) { return }
    $script:LastUiExMsg = $msg
    $script:LastUiExUtc = $nowU
    $whereTxt = ""
    try {
        if ($ex.InvocationInfo) {
            $fn = if ($ex.InvocationInfo.ScriptName) { [System.IO.Path]::GetFileName($ex.InvocationInfo.ScriptName) } else { "Inline" }
            $ln = $ex.InvocationInfo.ScriptLineNumber
            $codeFrag = if ($ex.InvocationInfo.Line) { ($ex.InvocationInfo.Line -replace '\s+', ' ').Trim() } else { "" }
            if ($codeFrag.Length -gt 80) { $codeFrag = $codeFrag.Substring(0, 80) + "..." }
            $whereTxt = if ($codeFrag) { " ($fn`:$ln | $codeFrag)" } else { " ($fn`:$ln)" }
        }
    } catch {}
    try {
        if (Get-Command Write-AppLog -ErrorAction SilentlyContinue) {
            Write-AppLog "UI_GUARD" ("[$srcTag]$whereTxt " + $msg)
            return
        }
    } catch {}
    try {
        $fbDir = Join-Path (Split-Path -Parent (Split-Path -Parent $PSCommandPath)) "logs"
        if (-not (Test-Path $fbDir)) { New-Item -ItemType Directory -Path $fbDir -Force | Out-Null }
        $fbLog = Join-Path $fbDir "bot_activity.log"
        [System.IO.File]::AppendAllText($fbLog, ("[" + (Get-Date).ToString("HH:mm:ss") + "] [UI_GUARD] [$srcTag]$whereTxt " + $msg + "`r`n"), [System.Text.Encoding]::UTF8)
    } catch {}
}
[System.Windows.Forms.Application]::add_ThreadException({
    param($sender, $e)
    try { & $script:RecordUnhandledUiError $e.Exception "WinForms" } catch {}
})
[AppDomain]::CurrentDomain.add_UnhandledException({
    param($sender, $e)
    try {
        $exObj = $e.ExceptionObject -as [Exception]
        if ($exObj) { & $script:RecordUnhandledUiError $exObj "AppDomain" }
    } catch {}
})

$createdUiMutex = $false
$script:AppSingleInstanceMutex = New-Object System.Threading.Mutex($true, "Local\Zigp_UI_SingleInstance", [ref]$createdUiMutex)
if (-not $createdUiMutex) {
    [System.Windows.Forms.MessageBox]::Show(
        ([System.Text.RegularExpressions.Regex]::Unescape("Tr\u1ee3 L\u00fd Zigp beta-0.0.1 \u0111ang ch\u1ea1y s\u1eb5n tr\u00ean m\u00e1y!`nVui l\u00f2ng s\u1eed d\u1ee5ng c\u1eeda s\u1ed5 \u0111ang m\u1edf.")),
        ([System.Text.RegularExpressions.Regex]::Unescape("Tr\u1ee3 L\u00fd Zigp beta-0.0.1")),
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information
    ) | Out-Null
    exit 99
}

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptDir
$CoreDir     = Join-Path $ScriptDir "Core"
$EngineDir   = Join-Path $ScriptDir "Engine"
$BotsDir     = Join-Path $ScriptDir "Bots"
$UiDir       = Join-Path $ScriptDir "UI"

$layeredModules = @(
    # Layer 1: Core Configuration & Win32 P/Invoke
    "Core\01_Config.ps1",
    "Core\02_Win32Native.ps1",

    # Layer 2: Save Decoder, IPC Flags, Proxy, Sandboxie & System Optimizer
    "Engine\01_SaveParser.ps1",
    "Engine\02_BoxFlagSync.ps1",
    "Engine\03_ProxyEngine.ps1",
    "Engine\04_SandboxManager.ps1",
    "Engine\07_BulkAccountEngine.ps1",
    "Engine\05_SystemOptimizer.ps1",
    "Engine\06_AutoUpdater.ps1",

    # Layer 3: Telemetry & 11 Background Automation Bots
    "Bots\01_TelemetryState.ps1",
    "Bots\02_WorldBot.ps1",
    "Bots\03_CityEconomyBot.ps1",
    "Bots\04_RewardAllianceBot.ps1",
    "Bots\05_CommanderRiftBot.ps1",
    "Bots\06_VisualTreesData.ps1",
    "Bots\07_AutoMarketBot.ps1",
    "Bots\08_AccountOpsBot.ps1",

    # Layer 4: GDI+ UI Kit, Feature/Tree Dialogs, Main Window & Orchestrator
    "UI\01_UiComponents.ps1",
    "UI\02_AccountDialogs.ps1",
    "UI\03_FeatureDialogs.ps1",
    "UI\04_StrategyDialogs.ps1",
    "UI\07_OrderDialogs.ps1",
    "UI\08_BoxContextDialogs.ps1",
    "UI\05_MainForm.ps1",
    "UI\06_Orchestrator.ps1"
)

foreach ($relMod in $layeredModules) {
    $modPath = Join-Path $ScriptDir $relMod
    if (-not (Test-Path $modPath)) {
        [System.Windows.Forms.MessageBox]::Show(
            "Missing module: $modPath",
            "Architecture Error",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        )
        exit 1
    }
    . $modPath
}
