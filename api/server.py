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
