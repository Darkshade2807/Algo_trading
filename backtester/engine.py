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
