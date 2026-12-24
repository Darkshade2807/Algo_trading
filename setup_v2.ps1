# ================================================================
#  AlgoTrader v2 — Full Setup Script
#  Run this in PowerShell inside E:\Algo Trading
#  Usage: paste into PowerShell and hit Enter
# ================================================================

# Create all folders
New-Item -ItemType Directory -Force -Path data, strategies, backtester, risk, api, screener, sentiment | Out-Null

# __init__.py files
foreach ($f in @("data","strategies","backtester","risk","api","screener","sentiment")) {
    "" | Out-File "$f\__init__.py" -Encoding utf8
}

# requirements.txt
@"
fastapi
uvicorn
praw
pandas
numpy
"@ | Out-File requirements.txt -Encoding utf8

# ── config.py ────────────────────────────────────────────────────────
@'
CONFIG = {
    "reddit_client_id":     "",
    "reddit_client_secret": "",
    "reddit_user_agent":    "AlgoTraderBot/1.0",
    "capital":              100_000,
    "risk_per_trade":       0.02,
    "stop_loss_pct":        0.015,
    "take_profit_pct":      0.04,
    "swing_stop_loss":      0.04,
    "swing_take_profit":    0.10,
    "max_open_positions":   5,
    "max_drawdown_pct":     0.99,
    "backtest_days":        7,
    "top_stocks_to_pick":   3,
    "api_host":             "0.0.0.0",
    "api_port":             8000,
}
'@ | Out-File config.py -Encoding utf8

# ── data\mock_data.py ────────────────────────────────────────────────
@'
import numpy as np
import pandas as pd
from datetime import datetime, timedelta

MOCK_STOCKS = {
    "RELIANCE":   {"start_price": 2800,  "volatility": 0.018, "drift": 0.0003},
    "TCS":        {"start_price": 3900,  "volatility": 0.015, "drift": 0.0002},
    "INFY":       {"start_price": 1500,  "volatility": 0.016, "drift": 0.0002},
    "HDFC":       {"start_price": 1600,  "volatility": 0.014, "drift": 0.0001},
    "NIFTY50":    {"start_price": 22000, "volatility": 0.012, "drift": 0.0002},
    "WIPRO":      {"start_price": 450,   "volatility": 0.019, "drift": 0.0001},
    "ICICIBANK":  {"start_price": 950,   "volatility": 0.016, "drift": 0.0002},
    "BAJFINANCE": {"start_price": 6800,  "volatility": 0.020, "drift": 0.0003},
    "TATAMOTORS": {"start_price": 500,   "volatility": 0.022, "drift": 0.0004},
    "ADANIENT":   {"start_price": 2400,  "volatility": 0.025, "drift": 0.0005},
}

def generate_ohlcv(symbol="RELIANCE", days=365, seed=42):
    np.random.seed(seed)
    p = MOCK_STOCKS.get(symbol, {"start_price": 1000, "volatility": 0.018, "drift": 0.0002})
    all_dates = []
    d = datetime(2023, 1, 2)
    while len(all_dates) < days:
        if d.weekday() < 5:
            all_dates.append(d)
        d += timedelta(days=1)
    n = len(all_dates)
    returns = np.random.normal(p["drift"], p["volatility"], n)
    prices = [p["start_price"]]
    for r in returns:
        prices.append(prices[-1] * np.exp(r))
    closes = np.array(prices[1:])
    daily_range = closes * np.random.uniform(0.005, 0.025, n)
    opens  = closes * np.random.uniform(0.995, 1.005, n)
    highs  = np.maximum(opens, closes) + daily_range * np.random.uniform(0.3, 1.0, n)
    lows   = np.minimum(opens, closes) - daily_range * np.random.uniform(0.3, 1.0, n)
    volume = (p["start_price"] * 100_000 * np.random.uniform(0.5, 2.0, n) * (1 + 3 * np.abs(returns))).astype(int)
    df = pd.DataFrame({"date": all_dates, "open": np.round(opens,2), "high": np.round(highs,2),
                       "low": np.round(lows,2), "close": np.round(closes,2), "volume": volume})
    df.set_index("date", inplace=True)
    return df

def get_available_symbols():
    return list(MOCK_STOCKS.keys())
'@ | Out-File data\mock_data.py -Encoding utf8

# ── strategies\base.py ───────────────────────────────────────────────
@'
from abc import ABC, abstractmethod
import pandas as pd

class BaseStrategy(ABC):
    def __init__(self, name):
        self.name = name
        self.params = {}

    @abstractmethod
    def generate_signals(self, df): pass

    def __repr__(self):
        return f"<Strategy: {self.name} | params={self.params}>"
'@ | Out-File strategies\base.py -Encoding utf8

# ── strategies\ma_crossover.py ───────────────────────────────────────
@'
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
'@ | Out-File strategies\ma_crossover.py -Encoding utf8

# ── strategies\rsi_strategy.py ───────────────────────────────────────
@'
import pandas as pd
from .base import BaseStrategy

class RSIStrategy(BaseStrategy):
    def __init__(self, period=10, oversold=38, overbought=62):
        super().__init__("RSI Mean Reversion")
        self.period = period; self.oversold = oversold; self.overbought = overbought
        self.params = {"rsi_period": period, "oversold": oversold, "overbought": overbought}

    def _rsi(self, s):
        d = s.diff()
        g = d.clip(lower=0).ewm(com=self.period-1, min_periods=self.period).mean()
        l = (-d.clip(upper=0)).ewm(com=self.period-1, min_periods=self.period).mean()
        return 100 - 100/(1 + g/l.replace(0,1e-10))

    def generate_signals(self, df):
        d = df.copy()
        d["rsi"] = self._rsi(d["close"])
        d["signal"] = 0
        d.loc[(d["rsi"] < self.oversold) & (d["rsi"].shift(1) >= self.oversold), "signal"] = 1
        d.loc[(d["rsi"] > self.overbought) & (d["rsi"].shift(1) <= self.overbought), "signal"] = -1
        return d.dropna(subset=["rsi"])
'@ | Out-File strategies\rsi_strategy.py -Encoding utf8

# ── strategies\intraday_momentum.py ─────────────────────────────────
@'
import pandas as pd
from .base import BaseStrategy

class IntradayMomentumStrategy(BaseStrategy):
    def __init__(self, breakout_bars=2, ema_exit=3, vol_multiplier=1.0):
        super().__init__("Intraday Momentum")
        self.breakout_bars = breakout_bars; self.ema_exit = ema_exit; self.vol_multiplier = vol_multiplier
        self.params = {"breakout_bars": breakout_bars, "ema_exit": ema_exit, "vol_multiplier": vol_multiplier}

    def generate_signals(self, df):
        d = df.copy()
        d["prev_high"]  = d["high"].shift(1).rolling(self.breakout_bars).max()
        d["ema_exit"]   = d["close"].ewm(span=self.ema_exit).mean()
        d["avg_volume"] = d["volume"].rolling(self.breakout_bars).mean()
        d["signal"] = 0
        d.loc[(d["close"] > d["prev_high"]) & (d["volume"] > d["avg_volume"] * self.vol_multiplier), "signal"] = 1
        d.loc[(d["close"] < d["ema_exit"]) & (d["signal"] == 0), "signal"] = -1
        return d.dropna(subset=["prev_high","ema_exit"])
'@ | Out-File strategies\intraday_momentum.py -Encoding utf8

# ── strategies\vwap_orb.py ───────────────────────────────────────────
@'
import pandas as pd
from .base import BaseStrategy

class VWAPORBStrategy(BaseStrategy):
    def __init__(self, orb_bars=2, vwap_window=5):
        super().__init__("VWAP + ORB")
        self.orb_bars = orb_bars; self.vwap_window = vwap_window
        self.params = {"orb_bars": orb_bars, "vwap_window": vwap_window}

    def _vwap(self, df, w):
        tp = (df["high"] + df["low"] + df["close"]) / 3
        return (tp * df["volume"]).rolling(w).sum() / df["volume"].rolling(w).sum()

    def generate_signals(self, df):
        d = df.copy()
        d["vwap"]     = self._vwap(d, self.vwap_window)
        d["orb_high"] = d["high"].rolling(self.orb_bars).max().shift(1)
        d["orb_low"]  = d["low"].rolling(self.orb_bars).min().shift(1)
        d["signal"] = 0
        d.loc[(d["close"] > d["orb_high"]) & (d["close"] > d["vwap"]), "signal"] = 1
        d.loc[(d["close"] < d["vwap"]) & (d["signal"] == 0), "signal"] = -1
        return d.dropna(subset=["vwap","orb_high"])
'@ | Out-File strategies\vwap_orb.py -Encoding utf8

# ── risk\risk_manager.py ─────────────────────────────────────────────
@'
from dataclasses import dataclass
from typing import Optional

@dataclass
class RiskConfig:
    capital: float = 100_000
    risk_per_trade: float = 0.02
    stop_loss_pct: float = 0.015
    take_profit_pct: float = 0.04
    max_drawdown_pct: float = 0.99
    max_open_positions: int = 5

@dataclass
class Trade:
    symbol: str; entry_price: float; entry_date: object
    quantity: int; direction: int
    stop_loss: float = 0.0; take_profit: float = 0.0
    exit_price: Optional[float] = None; exit_date: Optional[object] = None
    exit_reason: str = ""; pnl: float = 0.0

    def close(self, price, date, reason):
        self.exit_price = price; self.exit_date = date; self.exit_reason = reason
        self.pnl = (price - self.entry_price) * self.quantity * self.direction

class RiskManager:
    def __init__(self, config=None):
        self.config = config or RiskConfig()
        self.open_trades = []; self.closed_trades = []
        self.peak_capital = self.config.capital
        self.current_capital = self.config.capital
        self.halted = False

    def position_size(self, price):
        risk = self.current_capital * self.config.risk_per_trade
        loss = price * self.config.stop_loss_pct
        return max(1, int(risk / loss))

    def can_open_trade(self):
        return not self.halted and len(self.open_trades) < self.config.max_open_positions

    def open_trade(self, symbol, price, date, direction=1):
        if not self.can_open_trade() or self.current_capital < price:
            return None
        qty = self.position_size(price)
        qty = max(1, min(qty, int(self.current_capital * 0.33 / price)))
        cost = price * qty
        if cost > self.current_capital or qty < 1:
            return None
        t = Trade(symbol=symbol, entry_price=price, entry_date=date, quantity=qty, direction=direction,
                  stop_loss=price*(1-self.config.stop_loss_pct*direction),
                  take_profit=price*(1+self.config.take_profit_pct*direction))
        self.open_trades.append(t); self.current_capital -= cost
        return t

    def check_exits(self, price, date):
        exited, remaining = [], []
        for t in self.open_trades:
            if t.direction == 1:
                if price <= t.stop_loss:
                    t.close(price, date, "stop_loss"); exited.append(t); continue
                elif price >= t.take_profit:
                    t.close(price, date, "take_profit"); exited.append(t); continue
            remaining.append(t)
        for t in exited:
            self.closed_trades.append(t); self.current_capital += t.exit_price * t.quantity
        total = self.current_capital + sum(t.entry_price * t.quantity for t in self.open_trades)
        self.peak_capital = max(self.peak_capital, total)
        if (self.peak_capital - total) / self.peak_capital >= self.config.max_drawdown_pct:
            self.halted = True
        self.open_trades = remaining
        return exited

    def close_all(self, price, date):
        for t in self.open_trades:
            t.close(price, date, "end_of_backtest")
            self.closed_trades.append(t); self.current_capital += t.exit_price * t.quantity
        self.open_trades = []

    def summary(self):
        if not self.closed_trades:
            return {"total_trades":0,"winning_trades":0,"losing_trades":0,"win_rate":0,
                    "total_pnl":0,"avg_win":0,"avg_loss":0,"profit_factor":0,
                    "final_capital":round(self.current_capital,2),"return_pct":0}
        pnls = [t.pnl for t in self.closed_trades]
        wins = [p for p in pnls if p > 0]; losses = [p for p in pnls if p <= 0]
        return {
            "total_trades": len(self.closed_trades),
            "winning_trades": len(wins), "losing_trades": len(losses),
            "win_rate": round(len(wins)/len(self.closed_trades)*100, 2),
            "total_pnl": round(sum(pnls), 2),
            "avg_win": round(sum(wins)/len(wins), 2) if wins else 0,
            "avg_loss": round(sum(losses)/len(losses), 2) if losses else 0,
            "profit_factor": round(sum(wins)/abs(sum(losses)), 2) if losses else 999,
            "final_capital": round(self.current_capital, 2),
            "return_pct": round((self.current_capital-self.config.capital)/self.config.capital*100, 2),
        }
'@ | Out-File risk\risk_manager.py -Encoding utf8

# ── backtester\engine.py ─────────────────────────────────────────────
@'
import pandas as pd, sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from strategies.base import BaseStrategy
from risk.risk_manager import RiskManager, RiskConfig

class Backtester:
    def __init__(self, strategy, risk_config=None):
        self.strategy = strategy
        self.risk_config = risk_config or RiskConfig()

    def run(self, df, symbol="STOCK"):
        risk = RiskManager(self.risk_config)
        signals_df = self.strategy.generate_signals(df)
        if signals_df.empty:
            m = {"error":"Not enough data","strategy":self.strategy.name,"symbol":symbol,
                 "params":self.strategy.params,"total_trades":0,"total_pnl":0,"return_pct":0,
                 "final_capital":self.risk_config.capital,"win_rate":0,"winning_trades":0,
                 "losing_trades":0,"avg_win":0,"avg_loss":0,"profit_factor":0}
            return {"metrics":m,"equity_curve":pd.DataFrame(),"trade_log":pd.DataFrame(),"signals_df":signals_df}

        equity_curve, trade_log = [], []
        for date, row in signals_df.iterrows():
            price = row["close"]
            for t in risk.check_exits(price, date):
                trade_log.append({"symbol":symbol,"entry_date":t.entry_date,"exit_date":t.exit_date,
                    "entry_price":t.entry_price,"exit_price":t.exit_price,"quantity":t.quantity,
                    "direction":"LONG" if t.direction==1 else "SHORT","pnl":round(t.pnl,2),"exit_reason":t.exit_reason})
            if row["signal"] == 1 and risk.can_open_trade():
                risk.open_trade(symbol, price, date, 1)
            elif row["signal"] == -1:
                for t in list(risk.open_trades):
                    t.close(price, date, "signal_exit")
                    risk.closed_trades.append(t); risk.current_capital += t.exit_price * t.quantity
                    trade_log.append({"symbol":symbol,"entry_date":t.entry_date,"exit_date":t.exit_date,
                        "entry_price":t.entry_price,"exit_price":t.exit_price,"quantity":t.quantity,
                        "direction":"LONG","pnl":round(t.pnl,2),"exit_reason":"signal_exit"})
                risk.open_trades = []
            unrealized = sum((price-t.entry_price)*t.quantity for t in risk.open_trades)
            equity_curve.append({"date":date,"equity":round(risk.current_capital+unrealized,2)})

        risk.close_all(signals_df["close"].iloc[-1], signals_df.index[-1])
        m = risk.summary(); m.update({"strategy":self.strategy.name,"symbol":symbol,"params":self.strategy.params})
        return {"metrics":m,
                "equity_curve":pd.DataFrame(equity_curve).set_index("date"),
                "trade_log":pd.DataFrame(trade_log) if trade_log else pd.DataFrame(),
                "signals_df":signals_df}

    def print_report(self, result):
        m = result["metrics"]
        print(f"\n{'='*55}\n  {m['strategy']} on {m['symbol']}\n{'='*55}")
        for k,v in m.items():
            if k not in ("strategy","symbol","params"): print(f"  {k:<20}: {v}")
        print(f"{'='*55}")
'@ | Out-File backtester\engine.py -Encoding utf8

# ── sentiment\reddit_scraper.py ──────────────────────────────────────
@'
import re, time
from datetime import datetime
from collections import defaultdict

try: import praw; PRAW_AVAILABLE = True
except: PRAW_AVAILABLE = False

STOCK_KEYWORDS = {
    "RELIANCE":   ["reliance","ril"],
    "TCS":        ["tcs","tata consultancy"],
    "INFY":       ["infy","infosys"],
    "HDFC":       ["hdfc"],
    "NIFTY50":    ["nifty","nifty50"],
    "BAJFINANCE": ["bajaj finance","bajfinance"],
    "TATAMOTORS": ["tata motors","tatamotors"],
    "ADANIENT":   ["adani"],
    "ICICIBANK":  ["icici"],
    "WIPRO":      ["wipro"],
}
BULLISH = ["buy","bullish","long","breakout","upside","target","accumulate","strong","rally","calls","CE","support","bounce"]
BEARISH = ["sell","bearish","short","breakdown","downside","puts","PE","dump","crash","avoid","weak","resistance"]

MOCK_POSTS = [
    {"title":"RELIANCE breakout, RSI(14) good, 20 EMA 50 EMA crossover, target 3100","body":"strong buy","score":450,"comments":89},
    {"title":"TCS bearish divergence, MACD 12,26 crossover, RSI overbought","body":"sell puts","score":210,"comments":34},
    {"title":"Nifty ORB strategy working, Supertrend 7,3 filter","body":"intraday bullish","score":678,"comments":145},
    {"title":"INFY Bollinger band squeeze, RSI 35 oversold, buy","body":"accumulate","score":320,"comments":67},
    {"title":"HDFC 20 EMA 50 EMA crossover weekly, VWAP support","body":"bullish","score":190,"comments":28},
    {"title":"ADANIENT very risky avoid","body":"bearish negative dump","score":89,"comments":12},
    {"title":"BAJFINANCE RSI oversold daily, 200 EMA holding","body":"buy bullish","score":445,"comments":92},
    {"title":"TATAMOTORS momentum breakout strong volume","body":"intraday buy rally","score":512,"comments":110},
]

def _score(text):
    t = text.lower()
    b = sum(1 for w in BULLISH if w in t)
    br = sum(1 for w in BEARISH if w in t)
    total = b + br
    return round((b-br)/total, 3) if total else 0.0

def _stocks(text):
    t = text.lower()
    return [s for s, kws in STOCK_KEYWORDS.items() if any(k in t for k in kws)]

def get_sentiment_mock():
    scores = defaultdict(list)
    for post in MOCK_POSTS:
        text = post["title"] + " " + post["body"]
        s = _score(text); w = (post["score"]+post["comments"])/100
        for sym in _stocks(text):
            scores[sym].append(s*w)
    result = {}
    for sym, vals in scores.items():
        avg = sum(vals)/len(vals)
        result[sym] = {"sentiment_score":round(avg,3),"mention_count":len(vals),
                       "signal":"bullish" if avg>0.1 else "bearish" if avg<-0.1 else "neutral"}
    return {"source":"mock_reddit","timestamp":datetime.now().isoformat(),"stocks":result,
            "note":"Add Reddit API credentials in config.py to get live data"}

def get_sentiment(config=None):
    if config and config.get("reddit_client_id"):
        try:
            reddit = praw.Reddit(client_id=config["reddit_client_id"],
                client_secret=config["reddit_client_secret"],
                user_agent=config.get("reddit_user_agent","AlgoBot/1.0"), read_only=True)
            scores = defaultdict(list)
            for sub in ["IndianStockMarket","algotrading","IndiaInvestments"]:
                for post in reddit.subreddit(sub).hot(limit=50):
                    text = (post.title or "")+" "+(post.selftext or "")
                    s = _score(text); w = (post.score+post.num_comments)/100
                    for sym in _stocks(text): scores[sym].append(s*w)
                    time.sleep(0.1)
            result = {}
            for sym, vals in scores.items():
                avg = sum(vals)/len(vals)
                result[sym] = {"sentiment_score":round(avg,3),"mention_count":len(vals),
                               "signal":"bullish" if avg>0.1 else "bearish" if avg<-0.1 else "neutral"}
            return {"source":"live_reddit","timestamp":datetime.now().isoformat(),"stocks":result}
        except Exception as e:
            print(f"Reddit API error: {e}, using mock")
    return get_sentiment_mock()
'@ | Out-File sentiment\reddit_scraper.py -Encoding utf8

# ── screener\stock_screener.py ───────────────────────────────────────
@'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import numpy as np
import pandas as pd
from data.mock_data import generate_ohlcv

UNIVERSE = ["RELIANCE","TCS","INFY","HDFC","NIFTY50","WIPRO","ICICIBANK","BAJFINANCE","TATAMOTORS","ADANIENT"]

def _momentum(closes, w=10):
    if len(closes)<w+1: return 0.0
    return round((closes[-1]-closes[-(w+1)])/closes[-(w+1)]*100, 3)

def _volatility(closes, w=10):
    if len(closes)<w+1: return 0.0
    rets = [(closes[i]-closes[i-1])/closes[i-1] for i in range(-w,0)]
    return round(float(np.std(rets)*np.sqrt(252)*100), 3)

def _volume_ratio(volumes, w=10):
    if len(volumes)<w+1: return 1.0
    avg = np.mean(volumes[-(w+1):-1])
    return round(volumes[-1]/avg, 3) if avg else 1.0

def _rsi(closes, p=14):
    if len(closes)<p+1: return 50.0
    d = [closes[i]-closes[i-1] for i in range(-p,0)]
    g = sum(x for x in d if x>0)/p
    l = sum(-x for x in d if x<0)/p or 1e-10
    return round(100-100/(1+g/l), 2)

def decide_type(vol, mom):
    if vol>25 and abs(mom)>2: return "INTRADAY"
    if vol>18 and mom>1: return "INTRADAY"
    if mom>0.5: return "SWING"
    return "AVOID"

def screen_stocks(sentiment_data=None, top_n=3):
    sent_map = {}
    if sentiment_data and "stocks" in sentiment_data:
        sent_map = {s:i.get("sentiment_score",0) for s,i in sentiment_data["stocks"].items()}
    results = []
    for sym in UNIVERSE:
        try:
            df = generate_ohlcv(sym, days=30, seed=hash(sym)%1000)
            c = df["close"].tolist(); v = df["volume"].tolist()
            mom = _momentum(c); vol = _volatility(c); vr = _volume_ratio(v)
            rsi = _rsi(c); sent = sent_map.get(sym, 0.0)
            rs = 1.5 if 40<rsi<65 else 0.3 if rsi>75 else 0.5 if rsi<25 else 1.0
            score = mom*0.35 + vol*0.25 + vr*0.20 + sent*10*0.15 + rs*0.05
            tt = decide_type(vol, mom)
            results.append({"symbol":sym,"last_price":round(c[-1],2),"momentum":mom,
                "volatility":vol,"volume_ratio":vr,"rsi":rsi,"sentiment":sent,
                "composite_score":round(score,3),"trade_type":tt,
                "recommendation":"STRONG BUY" if score>4 and tt!="AVOID" else "BUY" if score>2 and tt!="AVOID" else "WATCH" if score>0 else "AVOID"})
        except Exception as e:
            results.append({"symbol":sym,"error":str(e)})
    results.sort(key=lambda x:(x.get("trade_type")!="INTRADAY",-x.get("composite_score",-999)))
    picks = [r for r in results if r.get("trade_type")!="AVOID"][:top_n]
    return {"timestamp":pd.Timestamp.now().isoformat(),"universe":len(UNIVERSE),"top_picks":picks,"all_stocks":results}
'@ | Out-File screener\stock_screener.py -Encoding utf8

# ── api\strategy_registry.py ─────────────────────────────────────────
@'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from strategies.ma_crossover import MACrossoverStrategy
from strategies.rsi_strategy import RSIStrategy
from strategies.intraday_momentum import IntradayMomentumStrategy
from strategies.vwap_orb import VWAPORBStrategy

_REGISTRY = {}

def _defaults():
    return {
        "ma_crossover":      MACrossoverStrategy(fast=5, slow=15),
        "rsi_reversion":     RSIStrategy(period=10, oversold=38, overbought=62),
        "intraday_momentum": IntradayMomentumStrategy(breakout_bars=2, ema_exit=3),
        "vwap_orb":          VWAPORBStrategy(orb_bars=2, vwap_window=5),
    }

def get_registry():
    global _REGISTRY
    if not _REGISTRY: _REGISTRY = _defaults()
    return _REGISTRY

def get_strategy(name): return get_registry().get(name)
def list_strategies(): return [{"name":k,"type":v.name,"params":v.params} for k,v in get_registry().items()]

def add_strategy(name, stype, params):
    builders = {
        "ma_crossover":      lambda p: MACrossoverStrategy(fast=p.get("fast",5), slow=p.get("slow",15)),
        "rsi":               lambda p: RSIStrategy(period=p.get("period",10), oversold=p.get("oversold",38), overbought=p.get("overbought",62)),
        "intraday_momentum": lambda p: IntradayMomentumStrategy(breakout_bars=p.get("breakout_bars",2), ema_exit=p.get("ema_exit",3)),
        "vwap_orb":          lambda p: VWAPORBStrategy(orb_bars=p.get("orb_bars",2), vwap_window=p.get("vwap_window",5)),
    }
    if stype not in builders: raise ValueError(f"Unknown type '{stype}'. Options: {list(builders)}")
    s = builders[stype](params); get_registry()[name] = s
    return {"name":name,"type":s.name,"params":s.params}

def update_strategy_params(name, params):
    if name not in get_registry(): raise KeyError(f"'{name}' not found")
    s = get_registry()[name]
    m = {**s.params, **params}
    tmap = {"MA Crossover":("ma_crossover",{"fast":m.get("fast_ma",5),"slow":m.get("slow_ma",15)}),
            "RSI Mean Reversion":("rsi",{"period":m.get("rsi_period",10),"oversold":m.get("oversold",38),"overbought":m.get("overbought",62)}),
            "Intraday Momentum":("intraday_momentum",m),"VWAP + ORB":("vwap_orb",m)}
    k, p = tmap.get(s.name, ("ma_crossover",{}))
    return add_strategy(name, k, p)

def remove_strategy(name):
    if name in get_registry(): del get_registry()[name]; return True
    return False
'@ | Out-File api\strategy_registry.py -Encoding utf8

# ── api\server.py ─────────────────────────────────────────────────────
@'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import Optional
import pandas as pd

from api.strategy_registry import list_strategies, get_strategy, add_strategy, update_strategy_params, remove_strategy
from backtester.engine import Backtester
from risk.risk_manager import RiskConfig
from screener.stock_screener import screen_stocks
from sentiment.reddit_scraper import get_sentiment
from data.mock_data import generate_ohlcv
from config import CONFIG

app = FastAPI(title="AlgoTrader API", version="2.0.0",
    description="Dynamic algo trading bot manager with Reddit sentiment and stock screening")
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

paper_trades = []

class AddStrategyRequest(BaseModel):
    name: str; strategy_type: str; params: dict = {}

class UpdateParamsRequest(BaseModel):
    params: dict

class PaperTradeRequest(BaseModel):
    strategy_name: str; symbol: str; capital: float = 100_000

def _rc(trade_type="SWING"):
    return RiskConfig(capital=CONFIG["capital"], risk_per_trade=CONFIG["risk_per_trade"],
        stop_loss_pct=CONFIG["stop_loss_pct"] if trade_type=="INTRADAY" else CONFIG["swing_stop_loss"],
        take_profit_pct=CONFIG["take_profit_pct"] if trade_type=="INTRADAY" else CONFIG["swing_take_profit"],
        max_open_positions=CONFIG["max_open_positions"], max_drawdown_pct=CONFIG["max_drawdown_pct"])

def _backtest(strat_name, symbol, days=7, trade_type="SWING"):
    s = get_strategy(strat_name)
    if not s: raise HTTPException(404, f"Strategy '{strat_name}' not found")
    warmup = max(days, 90)
    df = generate_ohlcv(symbol, days=warmup, seed=hash(symbol)%500)
    bt = Backtester(s, _rc(trade_type)); result = bt.run(df, symbol)
    m = result["metrics"]
    tl = []
    if not result["trade_log"].empty:
        tl = result["trade_log"].to_dict(orient="records")
        cutoff = df.index[-days]
        tl = [t for t in tl if str(t.get("entry_date","")) >= str(cutoff)]
        for t in tl:
            for k,v in t.items():
                if hasattr(v,"isoformat"): t[k] = str(v)
    week_pnl = sum(t["pnl"] for t in tl)
    return {"strategy":strat_name,"symbol":symbol,"days":days,"trade_type":trade_type,
            "week_pnl":round(week_pnl,2),"total_pnl":m.get("total_pnl",0),
            "metrics":m,"trade_log":tl,
            "equity_curve":result["equity_curve"]["equity"].tolist() if not result["equity_curve"].empty else []}

@app.get("/")
def health(): return {"status":"running","version":"2.0.0","bots":len(list_strategies())}

@app.get("/strategies")
def get_all(): return {"strategies":list_strategies()}

@app.post("/strategies")
def create(req: AddStrategyRequest):
    try: return {"created":add_strategy(req.name, req.strategy_type, req.params)}
    except ValueError as e: raise HTTPException(400, str(e))

@app.put("/strategies/{name}/params")
def update(name: str, req: UpdateParamsRequest):
    try: return {"updated":update_strategy_params(name, req.params)}
    except KeyError as e: raise HTTPException(404, str(e))

@app.delete("/strategies/{name}")
def delete(name: str):
    if remove_strategy(name): return {"deleted":name}
    raise HTTPException(404, f"'{name}' not found")

@app.get("/backtest/{strategy_name}/{symbol}")
def backtest(strategy_name: str, symbol: str, days: int=7, trade_type: str="SWING"):
    return _backtest(strategy_name, symbol, days, trade_type)

@app.get("/screener")
def screener(top_n: int=3):
    return screen_stocks(get_sentiment(CONFIG), top_n=top_n)

@app.get("/sentiment")
def sentiment(): return get_sentiment(CONFIG)

@app.get("/compare")
def compare(days: int=7):
    sentiment = get_sentiment(CONFIG)
    picks = screen_stocks(sentiment, top_n=3)["top_picks"]
    stocks = [s["symbol"] for s in picks] or ["RELIANCE","TCS","INFY"]
    lb = []
    for si in list_strategies():
        total = 0; per_stock = []
        for sym in stocks:
            tt = next((s.get("trade_type","SWING") for s in picks if s["symbol"]==sym), "SWING")
            try:
                r = _backtest(si["name"], sym, days, tt)
                pnl = r["week_pnl"]; total += pnl
                per_stock.append({"symbol":sym,"trade_type":tt,"week_pnl":pnl,"total_pnl":r["total_pnl"],"trades":len(r["trade_log"])})
            except: per_stock.append({"symbol":sym,"error":"failed"})
        lb.append({"strategy":si["name"],"type":si["type"],"week_pnl":round(total,2),"per_stock":per_stock})
    lb.sort(key=lambda x: x["week_pnl"], reverse=True)
    for i,e in enumerate(lb): e["rank"] = i+1
    return {"period_days":days,"stocks_tested":stocks,"leaderboard":lb}

@app.post("/paper-trade/start")
def start_pt(req: PaperTradeRequest):
    if not get_strategy(req.strategy_name): raise HTTPException(404, f"'{req.strategy_name}' not found")
    t = {"id":len(paper_trades)+1,"strategy":req.strategy_name,"symbol":req.symbol,
         "capital":req.capital,"status":"active","started_at":pd.Timestamp.now().isoformat(),"pnl_so_far":0}
    paper_trades.append(t); return {"started":t}

@app.get("/paper-trade/status")
def pt_status():
    for t in paper_trades:
        if t["status"]=="active":
            try: r = _backtest(t["strategy"],t["symbol"],7); t["pnl_so_far"] = r["week_pnl"]
            except: pass
    return {"paper_trades":paper_trades}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run("api.server:app", host=CONFIG["api_host"], port=CONFIG["api_port"], reload=True)
'@ | Out-File api\server.py -Encoding utf8

# ── main.py ───────────────────────────────────────────────────────────
@'
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from data.mock_data import generate_ohlcv
from strategies.ma_crossover import MACrossoverStrategy
from strategies.rsi_strategy import RSIStrategy
from strategies.intraday_momentum import IntradayMomentumStrategy
from strategies.vwap_orb import VWAPORBStrategy
from backtester.engine import Backtester
from risk.risk_manager import RiskConfig
from screener.stock_screener import screen_stocks
from sentiment.reddit_scraper import get_sentiment_mock

def run():
    print("\n" + "="*65)
    print("  ALGOTRADER v2 — 1 WEEK P&L REPORT")
    print("="*65)

    # Step 1: Get sentiment + screen for best stocks
    sentiment = get_sentiment_mock()
    screen = screen_stocks(sentiment, top_n=3)
    print("\n📡 Reddit Sentiment (mock):")
    for sym, info in sentiment["stocks"].items():
        print(f"   {sym:<12} {info['signal']:<8} score={info['sentiment_score']}")

    print("\n🔍 Screener Top Picks:")
    for p in screen["top_picks"]:
        print(f"   #{screen['top_picks'].index(p)+1} {p['symbol']:<12} {p['trade_type']:<10} score={p['composite_score']}")

    # Step 2: Run all 4 bots on top 3 stocks, report 7-day P&L
    stocks = [p["symbol"] for p in screen["top_picks"]]
    strats = [MACrossoverStrategy(5,15), RSIStrategy(10,38,62), IntradayMomentumStrategy(2,3), VWAPORBStrategy(2,5)]

    print(f"\n{'Bot':<26} {'Stock':<12} {'Type':<10} {'7d Trades':>9} {'7d P&L':>10} {'Year P&L':>10}")
    print("-"*80)

    leaderboard = []
    for s in strats:
        week_total = 0
        for sym in stocks:
            pick = next((p for p in screen["top_picks"] if p["symbol"]==sym), {})
            tt = pick.get("trade_type", "SWING")
            rc = RiskConfig(capital=100000, stop_loss_pct=0.015 if tt=="INTRADAY" else 0.04,
                            take_profit_pct=0.04 if tt=="INTRADAY" else 0.10,
                            max_drawdown_pct=0.99, max_open_positions=5)
            df = generate_ohlcv(sym, days=90, seed=hash(sym)%500)
            bt = Backtester(s, rc); r = bt.run(df, sym)
            tl = r["trade_log"]
            week_pnl, week_trades, year_pnl = 0, 0, 0
            if not tl.empty:
                cutoff = df.index[-7]
                week_df = tl[tl["entry_date"] >= cutoff]
                week_pnl = round(week_df["pnl"].sum(), 2)
                week_trades = len(week_df)
                year_pnl = round(tl["pnl"].sum(), 2)
            week_total += week_pnl
            print(f"  {s.name:<24} {sym:<12} {tt:<10} {week_trades:>9} {week_pnl:>10,.0f} {year_pnl:>10,.0f}")
        leaderboard.append((s.name, week_total))

    leaderboard.sort(key=lambda x:-x[1])
    print("\n🏆 WINNER THIS WEEK:")
    for i,(name,pnl) in enumerate(leaderboard):
        medal = ["🥇","🥈","🥉","  "][i]
        print(f"   {medal} {name:<26} 7d total P&L = Rs.{pnl:,.0f}")

    print("\n💡 To start the API server run:")
    print("   python -m uvicorn api.server:app --reload --port 8000")
    print("\n📖 API docs available at: http://localhost:8000/docs\n")

if __name__ == "__main__":
    run()
'@ | Out-File main.py -Encoding utf8

Write-Host ""
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host "  AlgoTrader v2 setup complete!" -ForegroundColor Green
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Yellow
Write-Host "  1. pip install -r requirements.txt"
Write-Host "  2. python main.py                        (run backtest + screener)"
Write-Host "  3. python -m uvicorn api.server:app --reload --port 8000  (start API)"
Write-Host "  4. Open http://localhost:8000/docs       (interactive API explorer)"
Write-Host ""
Write-Host "Key API endpoints:" -ForegroundColor Yellow
Write-Host "  GET  /screener          <- bot picks best stocks automatically"
Write-Host "  GET  /compare?days=7    <- leaderboard of all bots this week"
Write-Host "  GET  /sentiment         <- Reddit sentiment scores"
Write-Host "  GET  /backtest/rsi_reversion/INFY?days=7"
Write-Host "  POST /strategies        <- add a new bot dynamically"
Write-Host "  PUT  /strategies/rsi_reversion/params <- tune params live"
Write-Host ""
