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
