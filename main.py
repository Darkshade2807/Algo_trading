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
    print("  ALGOTRADER v2 â€” 1 WEEK P&L REPORT")
    print("="*65)

    # Step 1: Get sentiment + screen for best stocks
    sentiment = get_sentiment_mock()
    screen = screen_stocks(sentiment, top_n=3)
    print("\nðŸ“¡ Reddit Sentiment (mock):")
    for sym, info in sentiment["stocks"].items():
        print(f"   {sym:<12} {info['signal']:<8} score={info['sentiment_score']}")

    print("\nðŸ” Screener Top Picks:")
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
    print("\nðŸ† WINNER THIS WEEK:")
    for i,(name,pnl) in enumerate(leaderboard):
        medal = ["ðŸ¥‡","ðŸ¥ˆ","ðŸ¥‰","  "][i]
        print(f"   {medal} {name:<26} 7d total P&L = Rs.{pnl:,.0f}")

    print("\nðŸ’¡ To start the API server run:")
    print("   python -m uvicorn api.server:app --reload --port 8000")
    print("\nðŸ“– API docs available at: http://localhost:8000/docs\n")

if __name__ == "__main__":
    run()
