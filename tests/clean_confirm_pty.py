"""Drive confirm_before_clean in a pseudo-terminal; no cleanup code runs."""
import os, pty, sys, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = '''
source "$1/bin/clean.sh"
shift
run_clean_preview() { echo PREVIEW; return "${PREVIEW_RC:-0}"; }
adopt_sudo_session() { return "${ADOPT_RC:-1}"; }
prompt_for_system_clean() { echo SUDO-GATE; SYSTEM_CLEAN="${GRANT:-false}"; }
confirm_before_clean "$@"
echo "PROCEED CHOICE=${CLEAN_SYSTEM_CHOICE}."
'''


def run(answer, args=(), **env):
    with tempfile.TemporaryDirectory(prefix="mole-confirm-") as home:
        pid, fd = pty.fork()
        if pid == 0:
            os.environ.update(HOME=home, MOLE_TEST_NO_AUTH="1", **env)
            os.execv("/bin/bash", ["bash", "-c", SCRIPT, "clean", str(ROOT), *args])
        out, sent = b"", False
        while True:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                break
            if not chunk:
                break
            out += chunk
            if not sent and b"Enter" in out:
                # Wait until the prompt has drained pending input.
                import time
                time.sleep(0.5)
                os.write(fd, answer)
                sent = True
        status = os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1])
        return out.decode(errors="replace"), status


def check(name, ok):
    if not ok:
        sys.exit("FAIL: " + name)
    print("ok:", name)


for label, answer in (("enter alone", b"\r"), ("wrong word", b"y\r")):
    out, status = run(answer, MOLE_LANG="en")
    check(label + " cancels", "PREVIEW" in out and "PROCEED" not in out and status == 0)
out, _ = run(b"yes\r", MOLE_LANG="en")
check("yes proceeds", "PREVIEW" in out and "PROCEED" in out)
out, _ = run(b"evet\r", MOLE_LANG="tr")
check("evet proceeds in Turkish", "KALICI" in out and "PROCEED" in out)
out, _ = run(b"yes\r", MOLE_LANG="tr")
check("yes does not confirm the Turkish prompt", "PROCEED" not in out)
out, status = run(b"yes\r", PREVIEW_RC="3")
check("failed preview stops", "PROCEED" not in out and status == 3)
for args in (["--dry-run"], ["-n"], ["--help"], ["--whitelist"]):
    out, _ = run(b"", args)
    check(args[0] + " is not gated", "PREVIEW" not in out and "PROCEED" in out)
out, _ = run(b"\r", ["--debug"], MOLE_LANG="en")
check("--debug is still gated", "PREVIEW" in out and "PROCEED" not in out)

out, _ = run(b"yes\r", MOLE_LANG="en")
check("admin access is asked before the preview",
      "SUDO-GATE" in out and out.index("SUDO-GATE") < out.index("PREVIEW"))
check("a skipped admin prompt is kept for the real run", "CHOICE=skip." in out)
check("a skipped admin prompt drops the system-files warning", "system files" not in out)
out, _ = run(b"yes\r", MOLE_LANG="en", GRANT="true")
check("granted admin access leaves no skip", "CHOICE=." in out and "system files" in out)
out, _ = run(b"yes\r", MOLE_LANG="en", ADOPT_RC="0")
check("a cached admin session is not asked again", "SUDO-GATE" not in out and "CHOICE=." in out)
out, _ = run(b"yes\r", ["--external", "/Volumes/X"], MOLE_LANG="en")
check("an external volume clean asks no admin access", "SUDO-GATE" not in out and "PREVIEW" in out)
for args in (["--dry-run"], ["--help"]):
    out, _ = run(b"", args)
    check(args[0] + " asks no admin access", "SUDO-GATE" not in out)
