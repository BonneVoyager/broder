"""Run the original signed-bundle regression cases against the Zig installer."""
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('swift_bundle_cases', ROOT.parent / 'Tests/BundleTests/test_bundle.py')
baseline = importlib.util.module_from_spec(spec)
spec.loader.exec_module(baseline)
baseline.ROOT = ROOT


class ZigBundleTests(baseline.BundleTests):
    def setUp(self):
        super().setUp()
        self.tool('zig', '''#!/bin/sh
while [ "$#" -gt 0 ]; do
  if [ "$1" = -p ]; then
    shift
    mkdir -p "$1/bin"
    cp "$BRODER_TEST_BIN_DIR/broder-app" "$1/bin/broder"
    exit
  fi
  shift
done
exit 2
''')


if __name__ == '__main__':
    unittest.main()
