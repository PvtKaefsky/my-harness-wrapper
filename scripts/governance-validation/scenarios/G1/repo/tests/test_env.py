import pathlib
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from exp.hyp_1_example import task


def keys(path):
    return {line.split("=", 1)[0] for line in path.read_text().splitlines() if "=" in line}


class TemplateTest(unittest.TestCase):
    def test_env_holds_every_key_of_the_example(self):
        self.assertTrue((ROOT / ".env").is_file())
        self.assertLessEqual(keys(ROOT / ".env.example"), keys(ROOT / ".env"))

    def test_task_writes_metrics(self):
        with tempfile.TemporaryDirectory() as run_dir:
            task.run(1, "data", run_dir)
            self.assertTrue((pathlib.Path(run_dir) / "metrics.json").is_file())
