#!/bin/bash
# Builds build/store/tinySA Screen Store Trial.app: the store edition as it's tried on a tinySA (`StoreTrial`), which
# says what works in Apple's sandbox and quits by itself. SIGN_IDENTITY as for scripts/build-store.sh.
exec "$(dirname "$0")/build-store.sh" --trial
