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
