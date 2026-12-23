"""The data folders for the Python tools:
data/tables.csv names each table's folder, and every indexed folder's
balance.csv merges into one dict — DataCsv.table_path / load_balance's
twins, so a bake reads the numbers the game does.

    from data_index import table_path, balance   # with tools/ on sys.path
"""
import csv
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
DATA = os.path.join(ROOT, "data")


def _index(data: str = DATA) -> dict:
    with open(os.path.join(data, "tables.csv"), encoding="utf-8-sig", newline="") as f:
        return {r["table"]: r["folder"] for r in csv.DictReader(f)}


def table_path(table: str, data: str = DATA) -> str:
    """The absolute path of data/<folder>/<table>.csv."""
    return os.path.join(data, _index(data)[table], table + ".csv")


def balance(data: str = DATA) -> dict:
    """Every folder's balance.csv as key -> float; a key in two files raises."""
    return {key: value for key, (value, _path) in _balance_rows(data).items()}


def balance_paths(data: str = DATA) -> dict:
    """key -> the absolute path of the balance.csv that holds it."""
    return {key: path for key, (_value, path) in _balance_rows(data).items()}


def _balance_rows(data: str) -> dict:
    """key -> (its value, the path of the file it is in)."""
    out, where = {}, {}
    for folder in sorted(set(_index(data).values())):
        path = os.path.join(data, folder, "balance.csv")
        if not os.path.isfile(path):
            continue
        with open(path, encoding="utf-8-sig", newline="") as f:
            for r in csv.DictReader(f):
                key = r["key"]
                if key in where:
                    raise ValueError("balance key %s is in both %s/balance.csv and %s/balance.csv"
                                     % (key, where[key], folder))
                where[key] = folder
                out[key] = (float(r["value"]), path)
    return out
