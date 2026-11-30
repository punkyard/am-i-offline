# am-i-offline Windows configuration — copy to config.ps1 next to am-i-offline.ps1 and edit.
# Environment variables take precedence over this file.

# REQUIRED: address of the captive-portal login page (from the browser when the
# portal pops up). Example:
# $PORTAL_URL = 'https://portal.example.edu:8003/index.php?zone=guest'
$PORTAL_URL = ''

# Optional overrides — the login form is auto-parsed by default:
# $LOGIN_ACTION = ''   # form action URL, if not the one in the page
# $METHOD       = 'POST'  # POST or GET
# $USER_FIELD   = ''     # name of the username input
# $PASS_FIELD   = ''     # name of the password input
# $EXTRA_DATA   = ''     # extra fields, e.g. 'domain=campus token=abc'

# Probe endpoints used to detect real internet ('url|expected body', or 'HTTP204'):
# $CHECK_SPECS = @('http://captive.apple.com/hotspot-detect.txt|Success', 'http://www.gstatic.com/generate_204|HTTP204')
