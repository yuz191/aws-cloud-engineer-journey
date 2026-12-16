# Week 12 walkthrough demo deploy
import csv, os, time
from flask import Flask, jsonify, request

app = Flask(__name__)
DATA_PATH = os.environ.get("PROPERTY_DATA_PATH", "rets_property_sample.csv")
# In AWS the task sets PROPERTY_TABLE and the app reads DynamoDB.
# Without it (local runs) the app still reads the CSV like before.
TABLE_NAME = os.environ.get("PROPERTY_TABLE")
VERSION = os.environ.get("APP_VERSION", "dev")
COLOR = os.environ.get("DEPLOY_COLOR", "local")

_table = None
_last_db_check = 0.0


def table():
    global _table
    if _table is None:
        import boto3

        _table = boto3.resource("dynamodb").Table(TABLE_NAME)
    return _table


def load_properties(city=None):
    if not TABLE_NAME:
        with open(DATA_PATH, newline="") as f:
            rows = list(csv.DictReader(f))
        if city:
            rows = [r for r in rows if r.get("L_City", "").lower() == city.lower()]
        return rows

    # The table is small, so a scan is fine. A city index would be the next step.
    rows, kwargs = [], {}
    while True:
        page = table().scan(**kwargs)
        rows.extend(page["Items"])
        if "LastEvaluatedKey" not in page:
            break
        kwargs["ExclusiveStartKey"] = page["LastEvaluatedKey"]
    if city:
        rows = [r for r in rows if r.get("L_City", "").lower() == city.lower()]
    return sorted(rows, key=lambda r: r["L_ListingID"])


def find_property(listing_id):
    if not TABLE_NAME:
        return next((r for r in load_properties() if r.get("L_ListingID") == listing_id), None)
    return table().get_item(Key={"L_ListingID": listing_id}).get("Item")


@app.route("/health")
def health():
    # The ALB uses this to decide if a task can get traffic, so it also checks
    # that the task can reach DynamoDB. The result is cached for 10 seconds.
    global _last_db_check
    if TABLE_NAME and time.time() - _last_db_check > 10:
        try:
            table().get_item(Key={"L_ListingID": "health-check"})
            _last_db_check = time.time()
        except Exception as e:
            return jsonify(status="error", error=type(e).__name__), 503
    return jsonify(status="ok", version=VERSION, color=COLOR)


@app.route("/properties")
def list_properties():
    return jsonify(load_properties(request.args.get("city"))[:50])


@app.route("/properties/<listing_id>")
def get_property(listing_id):
    match = find_property(listing_id)
    if not match:
        return jsonify(error="not found"), 404
    return jsonify(match)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
