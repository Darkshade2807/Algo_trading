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
