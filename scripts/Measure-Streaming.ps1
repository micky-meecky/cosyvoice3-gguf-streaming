[CmdletBinding(DefaultParameterSetName = 'Text')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Text')]
    [string]$Text,
    [Parameter(Mandatory, ParameterSetName = 'File')]
    [string]$TextFile,
    [string]$Language = 'zh',
    [string]$Voice = 'fleurs-zh',
    [string]$ServerUrl = 'http://127.0.0.1:5926',
    [string]$OutputPcm,
    [int]$TimeoutSeconds = 300,
    [int]$ChunkSize = 16384
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($PSCmdlet.ParameterSetName -eq 'File') {
    $Text = Get-Content -LiteralPath $TextFile -Raw -Encoding UTF8
}
$Text = $Text.Trim()
if ([string]::IsNullOrWhiteSpace($Text)) { throw 'Benchmark text is empty.' }
if ($ChunkSize -lt 512) { throw 'ChunkSize must be at least 512 bytes.' }

$payload = @{
    model = 'cosyvoice3-local'
    input = $Text
    language = $Language
    voice = $Voice
    response_format = 'pcm'
    stream = $true
    spoken_disclaimer = $false
} | ConvertTo-Json -Compress

$handler = [Net.Http.HttpClientHandler]::new()
$handler.UseProxy = $false
$client = [Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
$request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Post, ($ServerUrl.TrimEnd('/') + '/v1/audio/speech'))
$request.Content = [Net.Http.StringContent]::new($payload, [Text.Encoding]::UTF8, 'application/json')
$memory = [IO.MemoryStream]::new()
$timer = [Diagnostics.Stopwatch]::StartNew()
$firstByteMs = $null
$firstAudioMs = $null
$peak = 0
$pendingByte = $null

try {
    $response = $client.SendAsync($request, [Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
    if (-not $response.IsSuccessStatusCode) {
        $errorBody = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        throw "Speech request failed: $([int]$response.StatusCode) $errorBody"
    }
    $stream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
    $buffer = [byte[]]::new($ChunkSize)
    while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
        if ($null -eq $firstByteMs) { $firstByteMs = $timer.Elapsed.TotalMilliseconds }
        $memory.Write($buffer, 0, $read)

        $index = 0
        if ($null -ne $pendingByte -and $read -gt 0) {
            $sample = [BitConverter]::ToInt16([byte[]]@([byte]$pendingByte, $buffer[0]), 0)
            $amplitude = [Math]::Abs([int]$sample)
            if ($amplitude -gt $peak) { $peak = $amplitude }
            if ($null -eq $firstAudioMs -and $amplitude -gt 0) { $firstAudioMs = $timer.Elapsed.TotalMilliseconds }
            $pendingByte = $null
            $index = 1
        }
        while ($index + 1 -lt $read) {
            $sample = [BitConverter]::ToInt16($buffer, $index)
            $amplitude = [Math]::Abs([int]$sample)
            if ($amplitude -gt $peak) { $peak = $amplitude }
            if ($null -eq $firstAudioMs -and $amplitude -gt 0) { $firstAudioMs = $timer.Elapsed.TotalMilliseconds }
            $index += 2
        }
        if ($index -lt $read) { $pendingByte = $buffer[$index] }
    }
    $timer.Stop()
    if ($null -ne $pendingByte) { throw 'The streamed PCM response has an odd byte count.' }
    if ($memory.Length -eq 0) { throw 'The streamed PCM response is empty.' }
    if ($peak -eq 0) { throw 'The streamed PCM response is silent.' }

    if (-not [string]::IsNullOrWhiteSpace($OutputPcm)) {
        $outputPath = [IO.Path]::GetFullPath($OutputPcm)
        New-Item -ItemType Directory -Path (Split-Path -Parent $outputPath) -Force | Out-Null
        [IO.File]::WriteAllBytes($outputPath, $memory.ToArray())
    }

    $audioSeconds = $memory.Length / 2.0 / 24000.0
    [pscustomobject]@{
        TextCharacters = $Text.Length
        Language = $Language
        Voice = $Voice
        SampleRate = 24000
        PcmBytes = $memory.Length
        PeakAmplitude = $peak
        FirstHttpBodyMs = [Math]::Round([double]$firstByteMs, 1)
        TtfaMs = [Math]::Round([double]$firstAudioMs, 1)
        GenerationMs = [Math]::Round($timer.Elapsed.TotalMilliseconds, 1)
        AudioSeconds = [Math]::Round($audioSeconds, 3)
        Rtf = [Math]::Round($timer.Elapsed.TotalSeconds / $audioSeconds, 4)
        OutputPcm = if ($OutputPcm) { [IO.Path]::GetFullPath($OutputPcm) } else { $null }
    } | ConvertTo-Json -Depth 4
} finally {
    $memory.Dispose()
    $request.Dispose()
    $client.Dispose()
    $handler.Dispose()
}
