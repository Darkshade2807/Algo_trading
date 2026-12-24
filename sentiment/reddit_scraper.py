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
