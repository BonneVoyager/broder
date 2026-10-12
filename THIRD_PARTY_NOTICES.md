# Chromium caBLE v2 reference

The Swift implementation in `Sources/FIDO` adapts the protocol, wire formats,
and state machines from Chromium's FIDO implementation:

- Repository: https://chromium.googlesource.com/chromium/src
- Revision: `23fe46e5561336adbfeb0948f99bcd9d8af22e41`
- `device/fido/cable/v2_handshake.{cc,h}`
- `device/fido/cable/noise.{cc,h}`
- `device/fido/cable/v2_constants.h`
- `device/fido/cable/v2_discovery.cc`
- `device/fido/cable/fido_tunnel_device.cc`
- `device/fido/cable/websocket_adapter.cc`
- `device/fido/ctap_{get_assertion,make_credential}_request.cc`
- `device/fido/device_response_converter.cc`
- `device/fido/authenticator_{get_assertion,make_credential}_response.cc`
- `device/fido/cable/v2_handshake_unittest.cc` (domain and decimal QR vectors)

Copyright 2017 The Chromium Authors

Copyright 2018 The Chromium Authors

Copyright 2020 The Chromium Authors

Cryptographic primitives are supplied by Apple's CryptoKit, CommonCrypto, and
Security frameworks. Raw DEFLATE uses the system zlib. The fixed test fixtures
are independently generated with Python's cryptography package; Python and
that package are not runtime dependencies of the application or test suite.

Chromium's license follows:

Copyright 2015 The Chromium Authors

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
