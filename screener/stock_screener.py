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
