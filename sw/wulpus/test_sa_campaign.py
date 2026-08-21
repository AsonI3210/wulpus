"""Lightweight tests for SA presets and logs session listing."""
import os
import tempfile
import unittest
import zipfile

from wulpus.sa_presets import SA_PAIR_COUNT, build_sa_64_pairs, build_sa_pair_config
from wulpus.wulpus_config_models import UsConfig


class TestSaPresets(unittest.TestCase):
    def test_build_sa_64_pairs(self):
        pairs = build_sa_64_pairs()
        self.assertEqual(len(pairs), SA_PAIR_COUNT)
        self.assertEqual(pairs[0], (0, 0))
        self.assertEqual(pairs[63], (7, 7))
        self.assertEqual(pairs[9], (1, 1))

    def test_build_sa_pair_config(self):
        base = UsConfig(num_acqs=10, meas_period=100000)
        conf = build_sa_pair_config(3, 5, base)
        self.assertEqual(len(conf.tx_rx_config), 1)
        self.assertEqual(conf.tx_rx_config[0].tx_channels, [3])
        self.assertEqual(conf.tx_rx_config[0].rx_channels, [5])
        self.assertEqual(conf.us_config.num_txrx_configs, 1)


class TestLogSessions(unittest.TestCase):
    def test_list_sessions(self):
        from wulpus.main import MEASUREMENTS_DIR, _list_log_sessions

        with tempfile.TemporaryDirectory() as tmp:
            session = os.path.join(tmp, "SA_test_session")
            os.makedirs(session)
            zpath = os.path.join(session, "pair_tx00_rx00.zip")
            with zipfile.ZipFile(zpath, "w") as zf:
                zf.writestr("dummy.txt", "x")

            orig = MEASUREMENTS_DIR
            try:
                import wulpus.main as main_mod
                main_mod.MEASUREMENTS_DIR = tmp
                sessions = _list_log_sessions()
                self.assertEqual(len(sessions), 1)
                self.assertEqual(sessions[0].id, "SA_test_session")
                self.assertEqual(sessions[0].zip_count, 1)
            finally:
                import wulpus.main as main_mod
                main_mod.MEASUREMENTS_DIR = orig


if __name__ == "__main__":
    unittest.main()
