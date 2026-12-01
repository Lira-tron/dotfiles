"""Exercise completion through real zsh and Television in an isolated tmux."""

from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import time
import unittest


SOURCE = Path(__file__).resolve().parents[1] / "home/.config/zsh/tv-tab.zsh"


@unittest.skipUnless(
    all(shutil.which(command) for command in ("zsh", "tv", "tmux", "carapace")),
    "zsh, Television, tmux and Carapace are required",
)
class TelevisionTabTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.socket = str(self.root / "tmux")
        self.buffer = self.root / "buffer"
        self.config = self.root / "init.zsh"
        self.config.write_text(
            "PROMPT='READY> '\n"
            "autoload -Uz compinit\n"
            f"compinit -d {shlex.quote(str(self.root / 'zcompdump'))}\n"
            "zstyle ':completion:*' group-name ''\n"
            "source <(carapace _carapace zsh)\n"
            f"source {shlex.quote(str(SOURCE))}\n"
            "_demo() { compadd alpha beta; }\n"
            "compdef _demo demo\n"
            f"_dump() {{ print -rn -- \"$BUFFER\" > {shlex.quote(str(self.buffer))}; }}\n"
            "zle -N _dump\n"
            "bindkey '^X^B' _dump\n"
            f"print ready > {shlex.quote(str(self.root / 'ready'))}\n"
        )
        self.tmux("new-session", "-d", "-x", "110", "-y", "30",
                  "-s", "test", "-c", str(self.root), "zsh", "-f")
        self.addCleanup(lambda: self.tmux("kill-server", check=False))
        self.type(f"source {shlex.quote(str(self.config))}")
        self.keys("Enter")
        self.wait(lambda: (self.root / "ready").exists())

    def tmux(self, *args, check=True):
        return subprocess.run(
            ["tmux", "-f", "/dev/null", "-S", self.socket, *args], check=check,
            capture_output=True, text=True,
        ).stdout

    def type(self, text):
        self.tmux("send-keys", "-t", "test", "-l", "--", text)

    def keys(self, *keys):
        self.tmux("send-keys", "-t", "test", *keys)

    def picker_visible(self):
        return "Results" in self.tmux("capture-pane", "-p", "-t", "test")

    def wait(self, condition):
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            if condition():
                return
            time.sleep(0.05)
        self.fail(self.tmux("capture-pane", "-p", "-t", "test"))

    def choose(self, text, query=None):
        self.type(text)
        self.keys("Tab")
        if query is not None:
            self.wait(self.picker_visible)
            self.type(query)
            self.keys("Enter")
            self.wait(lambda: not self.picker_visible())
        self.keys("C-x", "C-b")
        self.wait(self.buffer.exists)
        return self.buffer.read_text()

    def test_native_completion_uses_tv(self):
        self.assertEqual(self.choose("demo ", "beta"), "demo beta ")

    def test_carapace_completion_uses_tv(self):
        self.assertEqual(self.choose("git che", "cherry-pick"), "git cherry-pick ")

    def test_picker_shows_types_and_descriptions(self):
        self.type("_color() { _arguments '--color=[color]:color:(red green)'; }; compdef _color color")
        self.keys("Enter")
        self.type("_profile() { local -a profiles=('dev:Development' 'prod:Production'); _describe -t profiles profile profiles; }; compdef _profile profile")
        self.keys("Enter")
        for command, query, row in (
            ("git che", "cherry-pick", r"cherry-pick\s+command\s+Apply the changes"),
            ("git --", "--version", r"--version\s+option\s+display version information"),
            ("color --color=", "green", r"green\s+value"),
            ("profile ", "dev", r"dev\s+profiles\s+Development"),
        ):
            with self.subTest(command=command):
                self.type(command)
                self.keys("Tab")
                self.wait(self.picker_visible)
                # Filter so the expected row is visible even in a long option list.
                self.type(query)
                try:
                    self.wait(lambda: re.search(row, self.tmux("capture-pane", "-p", "-t", "test")))
                    self.assertRegex(self.tmux("capture-pane", "-p", "-t", "test"), row)
                finally:
                    self.keys("Escape")
                    self.wait(lambda: not self.picker_visible())
                    self.keys("C-u")

    def test_file_types_keep_filename_and_insert_only_the_selection(self):
        (self.root / "sample dir").mkdir()
        (self.root / "sample -- notes.txt").touch()
        self.type("cat sample")
        self.keys("Tab")
        self.wait(lambda: "notes.txt" in self.tmux("capture-pane", "-p", "-t", "test"))
        screen = self.tmux("capture-pane", "-p", "-t", "test")
        self.assertRegex(screen, r"sample dir/\s+dir")
        self.assertRegex(screen, r"sample -- notes.txt\s+file")
        self.type("notes")
        self.keys("Enter")
        self.wait(lambda: not self.picker_visible())
        self.keys("C-x", "C-b")
        self.wait(self.buffer.exists)
        self.assertEqual(self.buffer.read_text(), r"cat sample\ --\ notes.txt ")

    def test_native_file_types_resolve_nested_directories(self):
        (self.root / "parent" / "child").mkdir(parents=True)
        (self.root / "parent" / "file.txt").touch()
        self.type("_native() { _files; }; compdef _native native")
        self.keys("Enter")
        self.type("native parent/")
        self.keys("Tab")
        self.wait(lambda: "file.txt" in self.tmux("capture-pane", "-p", "-t", "test"))
        screen = self.tmux("capture-pane", "-p", "-t", "test")
        self.assertRegex(screen, r"child\s+dir")
        self.assertRegex(screen, r"file.txt\s+file")

    def test_file_spaces_are_quoted_by_zsh(self):
        (self.root / "hello world.txt").touch()
        self.assertEqual(self.choose("cat hello"), r"cat hello\ world.txt ")

    def test_directory_prefix_is_preserved(self):
        (self.root / "parent" / "child").mkdir(parents=True)
        self.assertEqual(self.choose("cd parent/ch"), "cd parent/child/")

    def test_open_quote_is_preserved(self):
        (self.root / "hello world.txt").touch()
        self.assertEqual(self.choose('cat "hello'), 'cat "hello world.txt" ')

    def test_alias_keeps_its_original_spelling(self):
        self.type("alias g=git")
        self.keys("Enter")
        self.assertEqual(self.choose("g che", "cherry-pick"), "g cherry-pick ")

    def test_completion_in_middle_of_line_preserves_following_arguments(self):
        self.type("demo be --keep")
        self.keys("Left", "Left", "Left", "Left", "Left", "Left", "Left", "Tab")
        self.keys("C-x", "C-b")
        self.wait(self.buffer.exists)
        self.assertEqual(self.buffer.read_text(), "demo beta --keep")

    def test_option_value_prefix_is_preserved(self):
        self.type("_color() { _arguments '--color=[color]:color:(red green)'; }; compdef _color color")
        self.keys("Enter")
        self.assertEqual(self.choose("color --color=", "green"), "color --color=green ")

    def test_cancel_keeps_the_buffer(self):
        self.type("demo ")
        self.keys("Tab")
        self.wait(self.picker_visible)
        self.keys("Escape")
        self.wait(lambda: not self.picker_visible())
        self.keys("C-x", "C-b")
        self.wait(self.buffer.exists)
        self.assertEqual(self.buffer.read_text(), "demo ")

    def test_existing_compadd_wrapper_is_restored(self):
        self.type("compadd() { builtin compadd \"$@\"; };")
        self.keys("Enter")
        self.assertEqual(self.choose("demo al"), "demo alpha ")
        self.keys("C-u")
        self.type(f"print -r -- $functions[compadd] > {shlex.quote(str(self.root / 'wrapper'))}")
        self.keys("Enter")
        self.wait(lambda: (self.root / "wrapper").exists())
        self.assertIn('builtin compadd "$@"', (self.root / "wrapper").read_text())


if __name__ == "__main__":
    unittest.main()
