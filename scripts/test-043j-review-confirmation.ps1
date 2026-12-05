# BusinessPilot Step 043J — staging-only confirmation gate regression check.
# This sends requests WITHOUT confirm:true. It must never perform a review.
# Requires Windows PowerShell 5.1+ and a valid staging user's access JWT.
# Do not paste the token into chat or save it in the repository.

$ErrorActionPreference = 'Stop'
$functionUrl = 'https://jebtzfbywaemiwargyxb.supabase.co/functions/v1/businesspilot-review-transaction'

Write-Host 'BusinessPilot 043J: staging confirmation guard test'
Write-Host 'Only a staging login token is accepted for this test. No decisions will be confirmed.'
$secureToken = Read-Host 'Enter your staging user access JWT (hidden)' -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureToken)
try {
    $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
}
if ([string]::IsNullOrWhiteSpace($token)) {
    throw 'No access token was provided.'
}
$secureApiKey = Read-Host 'Enter staging Supabase publishable/anon key (hidden)' -AsSecureString
$apiKeyPtr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureApiKey)
try { $apiKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($apiKeyPtr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($apiKeyPtr) }
if ([string]::IsNullOrWhiteSpace($apiKey)) { throw 'No Supabase API key provided.' }

# Validly formatted, intentionally nonexistent identifiers. The confirmation
# check must happen BEFORE ownership, transaction lookup, or any database write.
$baseBody = @{
    business_id    = '11111111-1111-4111-8111-111111111111'
    transaction_id = '22222222-2222-4222-8222-222222222222'
    decision       = 'excluded'
    reason         = 'Staging confirmation guard regression check'
    dry_run        = $false
}

$cases = @(
    @{ name = 'confirm omitted'; includeConfirm = $false },
    @{ name = 'confirm false'; includeConfirm = $true }
)

try {
    foreach ($case in $cases) {
        $body = $baseBody.Clone()
        if ($case.includeConfirm) { $body['confirm'] = $false }

        $status = $null
        $responseBody = ''
        try {
            $response = Invoke-WebRequest -Uri $functionUrl -Method Post `
                -Headers @{ Authorization = "Bearer $token"; apikey = $apiKey } `
                -ContentType 'application/json' `
                -Body ($body | ConvertTo-Json -Compress) `
                -UseBasicParsing -ErrorAction Stop
            $status = [int]$response.StatusCode
            $responseBody = [string]$response.Content
        } catch [System.Net.WebException] {
            $httpResponse = $_.Exception.Response
            if ($null -eq $httpResponse) { throw }
            $status = [int]$httpResponse.StatusCode
            $reader = New-Object System.IO.StreamReader($httpResponse.GetResponseStream())
            try { $responseBody = $reader.ReadToEnd() }
            finally { $reader.Dispose(); $httpResponse.Dispose() }
        }

        $parsed = $null
        try { $parsed = $responseBody | ConvertFrom-Json }
        catch { throw "FAIL: $($case.name): response is not valid JSON (HTTP $status)." }

        if ($status -ne 400 -or $parsed.error -ne 'Explicit confirmation is required') {
            throw "FAIL: $($case.name): expected HTTP 400 confirmation rejection; received HTTP $status and error '$($parsed.error)'. No success should be assumed."
        }

        Write-Host "PASS: $($case.name) -> HTTP 400; explicit confirmation required"
    }
    Write-Host 'PASS: Both requests were rejected before the write path.'
} finally {
    $token = $null
    $apiKey = $null
    $secureToken = $null
    $secureApiKey = $null
}
