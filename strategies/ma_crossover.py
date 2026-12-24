import pandas as pd
from .base import BaseStrategy

class MACrossoverStrategy(BaseStrategy):
    def __init__(self, fast=5, slow=15):
        super().__init__("MA Crossover")
        self.fast = fast; self.slow = slow
        self.params = {"fast_ma": fast, "slow_ma": slow}

    def generate_signals(self, df):
        d = df.copy()
        d["fast_ma"] = d["close"].rolling(self.fast).mean()
        d["slow_ma"] = d["close"].rolling(self.slow).mean()
        d["position"] = 0
        d.loc[d["fast_ma"] > d["slow_ma"], "position"] = 1
        d.loc[d["fast_ma"] < d["slow_ma"], "position"] = -1
        d["signal"] = d["position"].diff()
        d.loc[d["signal"] > 0, "signal"] = 1
        d.loc[d["signal"] < 0, "signal"] = -1
        d.loc[d["signal"] == 0, "signal"] = 0
        return d.dropna(subset=["fast_ma","slow_ma"])
