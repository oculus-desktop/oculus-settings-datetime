#!/usr/bin/env python3
# Builds data/us-places.tsv from the US Census Bureau's Gazetteer "places" file (public domain):
# https://www.census.gov/geographies/reference-files/time-series/geo/gazetteer-files.html
# Usage: tools/make-us-places.py 2026_Gaz_place_national.txt > data/us-places.tsv
import csv, re, sys

STATES = dict(s.split(":") for s in """AL:Alabama|AK:Alaska|AZ:Arizona|AR:Arkansas|CA:California|CO:Colorado|CT:Connecticut|DE:Delaware|DC:District of Columbia|FL:Florida|GA:Georgia|HI:Hawaii|ID:Idaho|IL:Illinois|IN:Indiana|IA:Iowa|KS:Kansas|KY:Kentucky|LA:Louisiana|ME:Maine|MD:Maryland|MA:Massachusetts|MI:Michigan|MN:Minnesota|MS:Mississippi|MO:Missouri|MT:Montana|NE:Nebraska|NV:Nevada|NH:New Hampshire|NJ:New Jersey|NM:New Mexico|NY:New York|NC:North Carolina|ND:North Dakota|OH:Ohio|OK:Oklahoma|OR:Oregon|PA:Pennsylvania|PR:Puerto Rico|RI:Rhode Island|SC:South Carolina|SD:South Dakota|TN:Tennessee|TX:Texas|UT:Utah|VT:Vermont|VA:Virginia|WA:Washington|WV:West Virginia|WI:Wisconsin|WY:Wyoming""".replace("\n", "").split("|"))


def plain_name(name):
    # "Hiram city", "Abanda CDP", "Nashville-Davidson metropolitan government (balance)"
    name = re.sub(r"\s*\(balance\)$", "", name)
    words = name.split(" ")
    while len(words) > 1 and (words[-1] == "CDP" or words[-1].islower()):
        words.pop()
    return " ".join(words)


with open(sys.argv[1], encoding="utf-8-sig") as source:
    rows = csv.DictReader(source, delimiter="|")
    places = sorted({
        (plain_name(row["NAME"]), STATES[row["USPS"]],
         "%.4f" % float(row["INTPTLAT"]), "%.4f" % float(row["INTPTLONG"].strip()))
        for row in rows
    })

for place in places:
    print("\t".join(place))
