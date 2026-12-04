# Store the dbt connection settings in the Windows USER environment, so tools that are
# not started from a terminal (the dbt VS Code extension) can resolve the olist profile
# in ~/.dbt/profiles.yml.
#
#   .\scripts\set-user-env.ps1            # set (then restart VS Code completely)
#   .\scripts\set-user-env.ps1 -Remove    # remove them again
#
# Only DBT_OLIST_* names are written, derived from the SNOWFLAKE_* values in .env
# (DBT_OLIST_DEV_SCHEMA is copied as is).
# Generic SNOWFLAKE_* names must not be set user-wide: other projects on the same
# machine read those names, and python-dotenv does not override variables that
# already exist, so a user-wide value would silently replace their own .env.
#
# Trade-off: the key passphrase is stored in the user environment (HKCU\Environment)
# as well as in .env. Both are local to this Windows account.

param([switch]$Remove)

# SNOWFLAKE_* in .env  ->  DBT_OLIST_* read by the dbt profile
$map = [ordered]@{
    SNOWFLAKE_ACCOUNT                = "DBT_OLIST_ACCOUNT"
    SNOWFLAKE_USER                   = "DBT_OLIST_USER"
    SNOWFLAKE_PRIVATE_KEY_PATH       = "DBT_OLIST_PRIVATE_KEY_PATH"
    SNOWFLAKE_PRIVATE_KEY_PASSPHRASE = "DBT_OLIST_PRIVATE_KEY_PASSPHRASE"
    DBT_OLIST_DEV_SCHEMA             = "DBT_OLIST_DEV_SCHEMA"
}

if ($Remove) {
    foreach ($target in $map.Values) { [Environment]::SetEnvironmentVariable($target, $null, "User") }
    Write-Host "Removed $($map.Count) user environment variables: $($map.Values -join ', ')"
    return
}

# Load .env into this session (also sets DBT_OLIST_* here), then persist the mapped names.
. (Join-Path $PSScriptRoot "load-env.ps1")

foreach ($source in $map.Keys) {
    $value = [Environment]::GetEnvironmentVariable($source, "Process")
    if (-not $value) { throw "$source is missing from .env" }
    [Environment]::SetEnvironmentVariable($map[$source], $value, "User")
}
Write-Host "Set $($map.Count) user environment variables: $($map.Values -join ', ')"
Write-Host "Restart VS Code completely (close every window) so the dbt extension picks them up."
