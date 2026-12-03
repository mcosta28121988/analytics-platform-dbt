# Load the repo's .env into the CURRENT PowerShell session, so dbt (which does not read
# .env itself) can resolve {{ env_var('...') }} in ~/.dbt/profiles.yml.
#
#   . .\scripts\load-env.ps1      # note the leading dot: "dot-sourcing" keeps the variables
#
# Values are never printed. Only this terminal sees them; nothing is written to the
# user or machine environment. In CI (Phase 10) the same variables come from GitHub Secrets.

$envFile = Join-Path $PSScriptRoot "..\.env"
if (-not (Test-Path $envFile)) { throw ".env not found at $envFile (copy .env.example first)" }

$names = @()
foreach ($line in Get-Content $envFile) {
    if ($line -match '^\s*#' -or $line -notmatch '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$') { continue }
    $name = $Matches[1]
    $value = $Matches[2].Trim()
    if ($value.Length -ge 2 -and $value[0] -eq $value[-1] -and '"', "'" -contains $value[0]) {
        $value = $value.Substring(1, $value.Length - 2)
    }
    # Tools differ on expanding "~", so pass an absolute path.
    if ($value.StartsWith("~/") -or $value.StartsWith("~\")) {
        $value = Join-Path $HOME $value.Substring(2)
    }
    Set-Item -Path "Env:$name" -Value $value
    $names += $name
}
Write-Host "Loaded $($names.Count) variables from .env into this session: $($names -join ', ')"

# The dbt profile reads project-namespaced names (DBT_OLIST_*), so a user-wide setting
# for the dbt VS Code extension (scripts/set-user-env.ps1) cannot collide with other
# projects' SNOWFLAKE_* variables.
foreach ($suffix in "ACCOUNT", "USER", "PRIVATE_KEY_PATH", "PRIVATE_KEY_PASSPHRASE") {
    Set-Item -Path "Env:DBT_OLIST_$suffix" -Value (Get-Item -Path "Env:SNOWFLAKE_$suffix").Value
}
