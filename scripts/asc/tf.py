"""MODE=tf-status: STRICTLY READ-ONLY TestFlight status (GET only; asc_submit.call() refuses writes
because tf-status is not in WRITE). PUBLIC repo: prints no secrets, no tester emails/PII."""

def run(get, APP_ID):
    print(f"== MODE=tf-status  app {APP_ID}  (read-only)")
    d = get("/v1/builds", {"filter[app]": APP_ID, "sort": "-uploadedDate", "limit": 8,
                           "include": "preReleaseVersion,buildBetaDetail"})
    inc = {(i["type"], i["id"]): i for i in (d or {}).get("included", [])}
    print("  latest builds (version (train) processing | internal / external state):")
    for b in (d or {}).get("data", []):
        a = b["attributes"]; r = b["relationships"]
        p = (r.get("preReleaseVersion") or {}).get("data")
        bd = (r.get("buildBetaDetail") or {}).get("data")
        pv = inc.get(("preReleaseVersions", p["id"]), {}).get("attributes", {}).get("version") if p else "?"
        bda = inc.get(("buildBetaDetails", bd["id"]), {}).get("attributes", {}) if bd else {}
        print(f"    {a['version']} ({pv}) {a.get('processingState')} expired={a.get('expired')} uploaded={a.get('uploadedDate')} "
              f"| int={bda.get('internalBuildState')} ext={bda.get('externalBuildState')} id={b['id']}")
        s = get(f"/v1/builds/{b['id']}/betaAppReviewSubmission")
        sd = (s or {}).get("data")
        if sd:
            print(f"        betaAppReviewSubmission: state={sd['attributes'].get('betaReviewState')} submitted={sd['attributes'].get('submittedDate')}")
        g = get(f"/v1/builds/{b['id']}/betaGroups", {"limit": 20})
        print(f"        groups: {[x['attributes'].get('name') for x in (g or {}).get('data', [])]}")
        loc = get(f"/v1/builds/{b['id']}/betaBuildLocalizations", {"limit": 5})
        for l in (loc or {}).get("data", []):
            w = l["attributes"].get("whatsNew") or ""
            print(f"        whatToTest[{l['attributes'].get('locale')}]: {len(w)} chars: {w[:300]!r}")
    print("  beta groups:")
    gs = get(f"/v1/apps/{APP_ID}/betaGroups", {"limit": 20})
    for gr in (gs or {}).get("data", []):
        a = gr["attributes"]
        bl = get(f"/v1/betaGroups/{gr['id']}/builds", {"limit": 50})
        vers = sorted([int(x["attributes"]["version"]) for x in (bl or {}).get("data", []) if x["attributes"]["version"].isdigit()])
        print(f"    {a.get('name')} id={gr['id']} internal={a.get('isInternalGroup')} publicLinkEnabled={a.get('publicLinkEnabled')} "
              f"link={a.get('publicLink')} limit={a.get('publicLinkLimit')} feedback={a.get('feedbackEnabled')} builds(newest 6)={vers[-6:]}")
    bad = get(f"/v1/apps/{APP_ID}/betaAppReviewDetail")
    if bad:
        a = bad["data"]["attributes"]
        print(f"  betaAppReviewDetail: demoAccountRequired={a.get('demoAccountRequired')} contact={'set' if a.get('contactEmail') else 'MISSING'} notes={'set' if a.get('notes') else 'none'}")
    bal = get(f"/v1/apps/{APP_ID}/betaAppLocalizations", {"limit": 5})
    for l in (bal or {}).get("data", []):
        a = l["attributes"]
        print(f"  betaAppLocalization[{a.get('locale')}]: description={(a.get('description') or '')[:120]!r} feedbackEmail={'set' if a.get('feedbackEmail') else 'MISSING'}")
    vs = get(f"/v1/apps/{APP_ID}/appStoreVersions", {"filter[platform]": "IOS", "limit": 3})
    for v in (vs or {}).get("data", []):
        print(f"  appStoreVersion {v['attributes'].get('versionString')}: {v['attributes'].get('appStoreState')}")
