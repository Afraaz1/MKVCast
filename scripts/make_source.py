"""Writes the Feather/AltStore source from the repository's releases.

usage: make_source.py releases.json owner/repo output-folder [other-source.json ...]
releases.json is GitHub's answer to GET /repos/{owner}/{repo}/releases.
The apps in the other sources are listed too, exactly as they stand there.
"""
import json, sys

releases_file, repo, out = sys.argv[1:4]
others = [app for file in sys.argv[4:] for app in json.load(open(file))["apps"]]
assert all(app.get("bundleIdentifier") and app.get("iconURL") and app.get("versions") for app in others)
owner, name = repo.split("/")
raw = f"https://raw.githubusercontent.com/{repo}/gh-pages"
source_url = f"{raw}/source.json"

versions = []
for release in json.load(open(releases_file)):
    ipa = next((a for a in release["assets"] if a["name"].endswith(".ipa")), None)
    if release["draft"] or release["prerelease"] or not ipa:
        continue
    version = release["tag_name"].lstrip("v")
    versions.append({
        "version": version,
        "buildVersion": version.split(".")[-1],
        "date": release["published_at"],
        "localizedDescription": (release["body"] or "").strip() or "New version.",
        "downloadURL": ipa["browser_download_url"],
        "size": ipa["size"],
        "minOSVersion": "17.4",
    })
versions.sort(key=lambda v: [int(part) for part in v["version"].split(".")], reverse=True)
if not versions:
    sys.exit("No release with an IPA yet")
newest = versions[0]

about = ("A browser that finds MKV and other videos on web pages and sends them to your TV with AirPlay. "
         "The video is repackaged on the phone, so formats AirPlay does not take by itself still play.")
source = {
    "name": " and ".join(["MKVCast"] + [app["name"] for app in others]),
    "identifier": f"io.github.{owner.lower()}.mkvcast.source",
    "subtitle": f"Apps by {owner}",
    "website": f"https://github.com/{repo}",
    "iconURL": f"{raw}/icon.png",
    "tintColor": "4F6BF6",
    "apps": [{
        "name": "MKVCast",
        "bundleIdentifier": "io.github.afraaz1.mkvcast",
        "developerName": owner,
        "subtitle": "AirPlay MKV videos from the web",
        "localizedDescription": about,
        "iconURL": f"{raw}/icon.png",
        "tintColor": "4F6BF6",
        "category": "utilities",
        "versions": versions[:20],
        "appPermissions": {},
        # Older readers look for the newest version here.
        "version": newest["version"],
        "versionDate": newest["date"],
        "versionDescription": newest["localizedDescription"],
        "downloadURL": newest["downloadURL"],
        "size": newest["size"],
    }] + others,
    "news": [],
}
with open(f"{out}/source.json", "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)

page = open("site/index.html").read()
page = page.replace("{{SOURCE}}", source_url).replace("{{IPA}}", newest["downloadURL"]).replace("{{VERSION}}", newest["version"]).replace("{{REPO}}", repo)
with open(f"{out}/index.html", "w") as f:
    f.write(page)
for app in source["apps"]:
    print(app["name"], ", ".join(v["version"] for v in app["versions"]))
