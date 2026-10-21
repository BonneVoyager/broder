export function settingsFixture() {
  return {
    values: {
      'zoom.default': 1,
      'zoom.sites': { 'https://example.com': 1.25 },
      'permissions.location': 'ask',
      'permissions.microphone': 'ask',
      'permissions.camera': 'ask',
      'permissions.sites': { 'https://example.com': { microphone: 'block', camera: 'allow' } },
      'adblock.enabled': true,
      'downloads.directory': '/Users/example/Downloads',
    },
    status: {
      private: false,
      defaultBrowser: { isDefault: false, pending: false, error: '' },
      passkeysAvailable: true,
      adblock: { installed: true, updating: false, status: '', summary: 'EasyList installed · 72,419 rules' },
    },
  };
}
export function historyItem(id = '9223372036854775806') {
  return { id, title: '<img src=x onerror="alert(1)"> & café 日本語', url: 'https://example.com/?q=<script>alert(1)</script>', visitedAt: 1792548000 };
}
