## What & why

<!-- Short description of the change and the motivation. -->

## Checklist

- [ ] `shellcheck -S warning linux/autopilot.sh linux/install.sh linux/dtest` is clean
- [ ] `python3 -m py_compile linux/canary.py` passes
- [ ] every `windows/*.ps1` parses (CI does this too)
- [ ] the probe still tests the **direct** path (no proxy env), forces IPv4, uses DoH
- [ ] `.ps1` bodies kept **ASCII**
- [ ] docs updated (README / README.ru / docs/ARCHITECTURE) if behaviour changed

## Tested on

<!-- OS / zapret bundle version / what you actually ran. -->

## Related issues

<!-- e.g. Closes #12 -->
