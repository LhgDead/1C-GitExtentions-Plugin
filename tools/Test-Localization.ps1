param(
    [string]$PluginAssembly = (Join-Path $PSScriptRoot '..\artifacts\Debug\GitExtensions.OneC.Ibcmd.dll'),
    [string]$GitExtensionsPath = $env:GITEXTENSIONS_PATH
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
[void][Reflection.Assembly]::LoadFrom((Join-Path $GitExtensionsPath 'GitExtensions.Extensibility.dll'))
$assembly = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $PluginAssembly).Path)
$localization = $assembly.GetType('GitExtensions.OneC.Ibcmd.Localization', $true)
$settingType = $assembly.GetType('GitExtensions.OneC.Ibcmd.LanguageSetting', $true)
$flags = [Reflection.BindingFlags]'NonPublic,Instance'
$constructor = $localization.GetConstructors($flags)[0]
$preference = Join-Path $PSScriptRoot ("..\artifacts\language-" + [guid]::NewGuid() + ".txt")

# Exercise the real settings control, including reopening it after each save.
try {
    $expected = 'system'
    foreach ($next in 'en', 'ru', 'system') {
        $setting = $settingType.GetConstructors($flags)[0].Invoke(@([string]$preference))
        $binding = $setting.CreateControlBinding()
        $control = $binding.GetControl()
        try {
            $binding.LoadSetting($null)
            if ($control.SelectedItem.Code -cne $expected) { throw "Expected saved choice $expected" }
            $control.SelectedItem = $control.Items | Where-Object Code -eq $next
            $binding.SaveSetting($null)
            if ([IO.File]::ReadAllText($preference) -cne $next) { throw "Choice not saved: $next" }
            $expected = $next
        }
        finally { $control.Dispose() }
    }
}
finally {
    if (Test-Path -LiteralPath $preference) { Remove-Item -LiteralPath $preference }
}

foreach ($case in @(
    @('system', 'en-GB', 'Import and apply'),
    @('system', 'ru-RU', 'Загрузить и применить'),
    @('system', 'fr-FR', 'Загрузить и применить'),
    @('ru', 'en-US', 'Загрузить и применить'),
    @('en', 'ru-RU', 'Import and apply')
)) {
    $ui = $constructor.Invoke(@($case[0], [Globalization.CultureInfo]::GetCultureInfo($case[1])))
    $title = $localization.GetProperty('Item', $flags).GetValue($ui, @('ImportTitle'))
    if ($title -cne $case[2]) { throw "Incorrect title for $case" }
}

# Check the compiled resources so both build paths can be tested.
$reference = $null
foreach ($language in $localization.GetField('Languages', [Reflection.BindingFlags]'NonPublic,Static').GetValue($null)) {
    if ($language.Code -eq 'system') { continue }
    $name = "GitExtensions.OneC.Ibcmd.Resources.Strings_$($language.Code).resources"
    $reader = [Resources.ResourceReader]::new($assembly.GetManifestResourceStream($name))
    try {
        $signature = foreach ($entry in $reader.GetEnumerator()) {
            if ([string]::IsNullOrWhiteSpace($entry.Value)) { throw "Empty translation: $($entry.Key)" }
            $entry.Key + '=' + ([regex]::Matches($entry.Value, '\{\d+\}').Value -join ',')
        }
        if ($null -eq $reference) { $reference = $signature }
        elseif (Compare-Object $reference $signature -CaseSensitive) { throw "Keys or placeholders differ in $name" }
    }
    finally { $reader.Dispose() }
}
Write-Output "PASS: language preferences, regional fallback and $($reference.Count) translation keys."
