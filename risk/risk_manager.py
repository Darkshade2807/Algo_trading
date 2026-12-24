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
