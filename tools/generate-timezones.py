"""Regenerate the data block in 1-timezone.lua from an unpacked IANA tzdb release."""

import argparse
import json
import subprocess
import tempfile
from collections import defaultdict
from datetime import UTC, datetime
from pathlib import Path
from zoneinfo import ZoneInfo

ZONE_SOURCES = (
    "africa",
    "antarctica",
    "asia",
    "australasia",
    "europe",
    "northamerica",
    "southamerica",
    "etcetera",
    "backward",
)
DISPLAY_NAMES = {"Atlantic/Reykjavik": "Reykjavík"}
START = "-- BEGIN GENERATED TIMEZONE DATA\n"
END = "-- END GENERATED TIMEZONE DATA"


def rows(path):
    for line in path.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            yield line.split("\t")


def quote(value):
    return json.dumps(value, ensure_ascii=False)


def generate(source, compiled):
    version = (source / "version").read_text(encoding="utf-8").strip()
    year = int(version[:4]) + 1
    probes = [datetime(year, month, 15, 12, tzinfo=UTC) for month in (1, 4, 7, 10)]
    countries = dict(rows(source / "iso3166.tab"))
    representatives = {
        identifier for _, _, identifier, *_ in rows(source / "zone1970.tab")
    }
    places = {
        identifier: country for country, _, identifier, *_ in rows(source / "zone.tab")
    }
    places.update(
        {
            identifier: countries_str.split(",")[0]
            for countries_str, _, identifier, *_ in rows(source / "zone1970.tab")
            if identifier not in places
        }
    )
    links = {}
    for name in ZONE_SOURCES:
        for line in (source / name).read_text(encoding="utf-8").splitlines():
            fields = line.split()
            if fields and fields[0] == "Link":
                links[fields[2]] = fields[1]

    def representative(identifier):
        while identifier in links:
            identifier = links[identifier]
        return identifier

    aliases = defaultdict(list)
    for alias in sorted(links.keys() - places.keys()):
        target = representative(alias)
        if target in representatives:
            aliases[target].append(alias)

    timestamps = ", ".join(str(int(probe.timestamp())) for probe in probes)
    yield f"tzdb_version = {quote(version)}"
    yield f"zone_probes = {{ {timestamps} }}"
    yield "zone_places = {"
    for identifier, country in sorted(places.items()):
        target = representative(identifier)
        if target not in representatives:
            raise ValueError(f"{identifier} has no representative zone")
        city = DISPLAY_NAMES.get(
            identifier, identifier.rsplit("/", 1)[1].replace("_", " ")
        )
        names = " ".join(aliases[identifier])
        fields = ", ".join(
            f"{key} = {quote(value)}"
            for key, value in (
                ("id", identifier),
                ("zone", target),
                ("city", city),
                ("country", countries[country]),
                ("code", country),
                ("aliases", names),
            )
        )
        yield f"    {{ {fields} }},"
    yield "}"
    yield "zone_files = {"
    for identifier in sorted(representatives):
        path = compiled / identifier
        with path.open("rb") as file:
            zone = ZoneInfo.from_file(file, identifier)
        samples = " ".join(probe.astimezone(zone).strftime("%Z=%z") for probe in probes)
        yield f"    [{quote(identifier)}] = {{ samples = {quote(samples)}, hex = {quote(path.read_bytes().hex())} }},"
    yield "}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "tzdb", type=Path, help="directory containing the unpacked tzdata release"
    )
    args = parser.parse_args()
    source = args.tzdb.resolve()
    patch = Path(__file__).resolve().parents[1] / "1-timezone.lua"

    with tempfile.TemporaryDirectory(prefix="1-timezone-tzdb-") as compiled:
        subprocess.run(
            ["zic", "-b", "fat", "-d", compiled, *ZONE_SOURCES], cwd=source, check=True
        )
        body = "\n".join(generate(source, Path(compiled))) + "\n"

    before, old = patch.read_text(encoding="utf-8").split(START, 1)
    _, after = old.split(END, 1)
    patch.write_text(before + START + body + END + after, encoding="utf-8")


if __name__ == "__main__":
    main()
