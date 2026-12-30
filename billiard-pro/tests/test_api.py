from datetime import datetime, timedelta
import os
from pathlib import Path

os.environ["DATABASE_URL"] = "sqlite:///./test_billiard.db"
os.environ["ENABLE_SUPERADMIN_LOGIN"] = "true"
Path("test_billiard.db").unlink(missing_ok=True)

from fastapi.testclient import TestClient

from app.main import app


def get_auth_headers(client: TestClient, club_code: str, username: str, password: str):
    res = client.post(
        "/api/auth/login",
        json={"club_code": club_code, "username": username, "password": password},
    )
    assert res.status_code == 200
    token = res.json()["access_token"]
    return {"Authorization": f"Bearer {token}"}


def test_saas_multi_tenant_and_billiard_lifecycle():
    with TestClient(app) as client:
        # 1. 5-digit Club lookup checks
        assert client.get("/api/clubs/lookup/10001").status_code == 200
        assert client.get("/api/clubs/lookup/samar").json()["is_master"] is True
        assert client.get("/api/clubs/lookup/123").status_code == 400
        assert client.get("/api/clubs/lookup/99999").status_code == 404

        # 2. SuperAdmin creates a second club and gets a unique 5-digit ID
        super_headers = get_auth_headers(client, "samar", "superadmin", "super123")
        new_club = client.post(
            "/api/clubs",
            json={
                "name": "Royal Billiard",
                "owner_phone": "+998901110000",
                "tables_count": 4,
                "subscription_days": 30,
            },
            headers=super_headers,
        )
        assert new_club.status_code == 201
        club2_code = new_club.json()["club_code"]
        club2_id = new_club.json()["id"]
        assert len(club2_code) == 5 and club2_code.isdigit()

        # Club #2 can log in with its own 5-digit code and has 4 tables
        club2_admin = get_auth_headers(client, club2_code, "admin", "admin123")
        club2_tables = client.get("/api/tables", headers=club2_admin).json()
        assert len(club2_tables) == 4

        # 3. Demo Club (10001) isolation & RBAC checks
        admin_headers = get_auth_headers(client, "10001", "admin", "admin123")
        cashier_headers = get_auth_headers(client, "10001", "kassir", "kassir123")
        tables = client.get("/api/tables", headers=cashier_headers).json()
        assert len(tables) >= 6
        table_id = tables[0]["id"]

        # Cross-tenant isolation: Club 10001 cannot start or edit Club 2's table
        assert client.post(f"/api/tables/{club2_tables[0]['id']}/start", json={"mode": "open"}, headers=cashier_headers).status_code == 404
        assert client.put(f"/api/tables/{club2_tables[0]['id']}", json={"name": "Hacked"}, headers=admin_headers).status_code == 404

        # Cashier restrictions
        assert client.post(f"/api/relays/{table_id}/toggle", json={"turn_on": True}, headers=cashier_headers).status_code == 403
        assert client.get("/api/relays/logs", headers=cashier_headers).status_code == 403
        assert client.get("/api/shifts/analytics", headers=cashier_headers).status_code == 403
        assert client.get("/api/shifts/history", headers=cashier_headers).status_code == 403
        assert client.get("/api/auth/users", headers=cashier_headers).status_code == 403
        assert client.get("/api/clubs", headers=admin_headers).status_code == 403

        # 4. Cashier POS workflow + debt + repayment included in shift cash_total
        assert client.post("/api/shifts/open", json={"opening_cash": 100000}, headers=cashier_headers).status_code in (201, 400)
        assert client.post(f"/api/tables/{table_id}/start", json={"mode": "open"}, headers=cashier_headers).json()["light_on"] is True
        bar_items = client.get("/api/bar/items", headers=cashier_headers).json()
        assert client.post(
            f"/api/tables/{table_id}/bar-orders",
            json={"bar_item_id": bar_items[0]["id"], "quantity": 2},
            headers=cashier_headers,
        ).status_code == 200
        assert client.post(
            f"/api/tables/{table_id}/stop",
            json={"payment_method": "debt", "debtor_name": "Jasur", "debtor_phone": "+998909998877"},
            headers=cashier_headers,
        ).status_code == 200

        debtors = client.get("/api/debtors", headers=cashier_headers).json()
        jasur = next(d for d in debtors if d["phone"] == "+998909998877")
        assert client.post(
            f"/api/debtors/{jasur['id']}/pay",
            json={"amount": jasur["total_debt"], "payment_method": "cash"},
            headers=cashier_headers,
        ).status_code == 200

        # Shift expected_cash must include opening_cash + repaid debt cash
        cur_shift = client.get("/api/shifts/current", headers=cashier_headers).json()["shift"]
        assert cur_shift["cash_total"] >= jasur["total_debt"]

        # 5. Standalone bar sale & independent reservations
        assert client.post(
            "/api/bar/sell",
            json={"items": [{"bar_item_id": bar_items[0]["id"], "quantity": 1}], "payment_method": "cash"},
            headers=cashier_headers,
        ).status_code == 201

        res_dt = (datetime.now() + timedelta(hours=3)).isoformat()
        assert client.post(
            "/api/reservations",
            json={
                "table_id": tables[1]["id"],
                "customer_name": "Dilshod",
                "phone": "+998901112233",
                "reserved_for": res_dt,
                "duration_minutes": 60,
            },
            headers=cashier_headers,
        ).status_code == 201

        # 6. SuperAdmin blocks Club #2 -> Club #2 immediately gets 403 even with existing token
        assert client.put(f"/api/clubs/{club2_id}", json={"is_active": False}, headers=super_headers).status_code == 200
        assert client.get("/api/tables", headers=club2_admin).status_code == 403
        assert client.get(f"/api/clubs/lookup/{club2_code}").status_code == 403

        # 7. Security checks: headers, image URL category, change-password works
        health_res = client.get("/api/health")
        assert health_res.headers.get("x-content-type-options") == "nosniff"
        assert health_res.headers.get("x-frame-options") == "DENY"

        cat_res = client.post(
            "/api/bar/categories",
            json={"name": f"Energetiklar-{int(datetime.now().timestamp())}"},
            headers=admin_headers,
        )
        assert cat_res.status_code == 201
        cat_id = cat_res.json()["id"]

        # Create grouped variant item and move category
        v_item = client.post(
            "/api/bar/items",
            json={
                "category_id": cat_id,
                "name": "Coca-Cola 1L",
                "group_name": "Coca-Cola",
                "variant_label": "1L",
                "price": 16000,
                "stock_qty": 10,
            },
            headers=admin_headers,
        )
        assert v_item.status_code == 201
        assert client.put(
            f"/api/bar/items/{v_item.json()['id']}",
            json={"category_id": bar_items[0]["category_id"]},
            headers=admin_headers,
        ).status_code == 200
        assert client.delete(f"/api/bar/categories/{cat_id}", headers=admin_headers).status_code == 200

        assert client.post(
            "/api/auth/change-password",
            json={"old_password": "admin123", "new_password": "admin456"},
            headers=admin_headers,
        ).status_code == 200
        new_admin_headers = get_auth_headers(client, "10001", "admin", "admin456")
        assert client.post(
            "/api/auth/change-password",
            json={"old_password": "admin456", "new_password": "admin123"},
            headers=new_admin_headers,
        ).status_code == 200

        # 8. Role-based Archive checks: Cashier current-shift only; Admin full + CSV
        assert client.get("/api/archive/sessions", headers=cashier_headers).status_code == 200
        assert client.get("/api/archive/bar-sales", headers=cashier_headers).status_code == 200
        assert client.get("/api/archive/debt-payments", headers=cashier_headers).status_code == 200
        assert client.get("/api/archive/shifts", headers=cashier_headers).status_code == 403
        assert client.get("/api/archive/stock-movements", headers=cashier_headers).status_code == 403
        assert client.get("/api/archive/export/csv", headers=cashier_headers).status_code == 403

        assert client.get("/api/archive/sessions", headers=admin_headers).status_code == 200
        assert client.get("/api/archive/shifts", headers=admin_headers).status_code == 200
        assert client.get("/api/archive/stock-movements", headers=admin_headers).status_code == 200
        csv_res = client.get("/api/archive/export/csv", headers=admin_headers)
        assert csv_res.status_code == 200 and "Stol" in csv_res.text

        # 9. Receipt config: cashier read-only, admin can update
        assert client.get("/api/receipt-config", headers=cashier_headers).status_code == 200
        assert client.put("/api/receipt-config", json={"paper_width": "58mm"}, headers=cashier_headers).status_code == 403
        rcpt_up = client.put(
            "/api/receipt-config",
            json={"paper_width": "58mm", "auto_open": True, "auto_print": False, "header_text": "Toshkent", "footer_text": "Rahmat!"},
            headers=admin_headers,
        )
        assert rcpt_up.status_code == 200 and rcpt_up.json()["paper_width"] == "58mm"

        # 10. Cancel active session restores bar stock and frees table
        assert client.post(f"/api/tables/{table_id}/start", json={"mode": "open"}, headers=cashier_headers).status_code == 200
        assert client.post(f"/api/tables/{table_id}/cancel", headers=cashier_headers).status_code == 200
        t0 = next(t for t in client.get("/api/tables", headers=cashier_headers).json() if t["id"] == table_id)
        assert t0["status"] == "free" and t0["light_on"] is False

        # 11. Audit logs: cashier blocked (403), admin sees all recorded actions
        assert client.get("/api/archive/audit-logs", headers=cashier_headers).status_code == 403
        audits = client.get("/api/archive/audit-logs", headers=admin_headers).json()
        assert len(audits) >= 5

        # 12. PIN system: admin blocked from PIN, cashier blocked from changing own password/PIN
        assert client.post("/api/auth/set-pin", json={"pin": "1111"}, headers=admin_headers).status_code == 403
        assert client.post("/api/auth/set-pin", json={"pin": "4545"}, headers=cashier_headers).status_code == 403
        assert client.post("/api/auth/change-password", json={"old_password": "kassir123", "new_password": "newpass123"}, headers=cashier_headers).status_code == 403
        assert client.post("/api/auth/pin-login", json={"club_code": "10001", "pin": "1111"}).status_code == 401
        assert client.post("/api/auth/pin-login", json={"club_code": "samar", "pin": "1111"}).status_code == 403
        # Barcode patch allowed for cashier
        bc_res = client.patch(f"/api/bar/items/{bar_items[0]['id']}/barcode", json={"barcode": "4780012345678"}, headers=cashier_headers)
        assert bc_res.status_code == 200 and bc_res.json()["barcode"] == "4780012345678"

        pin_res = client.post("/api/auth/pin-login", json={"club_code": "10001", "pin": "2222"})
        assert pin_res.status_code == 200
        assert pin_res.json()["user"]["username"] == "kassir"

        # Admin edits cashier username & PIN, clears PIN, then restores
        users_list = client.get("/api/auth/users", headers=admin_headers).json()
        cashier_u = next(u for u in users_list if u["username"] == "kassir")
        assert cashier_u["has_pin"] is True
        assert client.put(f"/api/auth/users/{cashier_u['id']}", json={"pin": "4545"}, headers=admin_headers).status_code == 200
        assert client.post("/api/auth/pin-login", json={"club_code": "10001", "pin": "4545"}).status_code == 200

        edit_res = client.put(
            f"/api/auth/users/{cashier_u['id']}",
            json={"username": "kassir_2", "clear_pin": True},
            headers=admin_headers,
        )
        assert edit_res.status_code == 200 and edit_res.json()["username"] == "kassir_2" and edit_res.json()["has_pin"] is False
        assert client.post("/api/auth/pin-login", json={"club_code": "10001", "pin": "4545"}).status_code == 401

        # Restore demo cashier username & PIN
        restore_res = client.put(
            f"/api/auth/users/{cashier_u['id']}",
            json={"username": "kassir", "pin": "2222"},
            headers=admin_headers,
        )
        assert restore_res.status_code == 200 and restore_res.json()["has_pin"] is True

        # 13. SuperAdmin inspects details, impersonates club2 admin, and deletes club2
        assert client.get(f"/api/clubs/{club2_id}/details", headers=super_headers).status_code == 200
        imp = client.post(f"/api/clubs/{club2_id}/impersonate", headers=super_headers)
        assert imp.status_code == 200 and imp.json()["user"]["role"] == "admin"
        assert client.delete(f"/api/clubs/{club2_id}", headers=super_headers).status_code == 200

        # 14. SaaS Plans & limits enforcement (default single 100k/table plan + custom limit test)
        plans = client.get("/api/plans", headers=super_headers).json()
        assert len(plans) == 1 and plans[0]["price_per_table"] == 100000
        mini = client.post(
            "/api/plans",
            json={"name": "MiniTest", "monthly_price": 0, "price_per_table": 45000, "max_tables": 1, "max_users": 2, "allow_tuya": False},
            headers=super_headers,
        )
        assert mini.status_code == 201
        mini_id = mini.json()["id"]
        c_mini = client.post(
            "/api/clubs",
            json={"name": "Mini Club", "plan_id": mini_id, "tables_count": 2},
            headers=super_headers,
        )
        assert c_mini.status_code == 201
        c_mini_id = c_mini.json()["id"]
        # Verify per-table SaaS price (1 table * 45000 = 45000)
        clubs_now = client.get("/api/clubs", headers=super_headers).json()
        mini_club_row = next(c for c in clubs_now if c["id"] == c_mini_id)
        assert mini_club_row["tables_count"] == 1 and mini_club_row["plan_price"] == 45000
        c_mini_adm = get_auth_headers(client, c_mini.json()["club_code"], "admin", "admin123")
        mini_tariffs = client.get("/api/tariffs", headers=c_mini_adm).json()
        # Adding 2nd table exceeds max_tables=1 -> 403
        assert client.post(
            "/api/tables",
            json={"name": "Stol #2", "tariff_id": mini_tariffs[0]["id"]},
            headers=c_mini_adm,
        ).status_code == 403
        # Enabling Tuya on MiniTest -> 403
        assert client.put(
            "/api/relays/tuya-config",
            json={"access_id": "abc", "region_url": "https://openapi.tuyaeu.com", "is_enabled": True},
            headers=c_mini_adm,
        ).status_code == 403
        assert client.delete(f"/api/clubs/{c_mini_id}", headers=super_headers).status_code == 200
        assert client.delete(f"/api/plans/{mini_id}", headers=super_headers).status_code == 200

        # 15. SaaS Billing: invoice creation, SuperAdmin approval, and Click webhook
        my_bill = client.get("/api/billing/my-status", headers=admin_headers)
        assert my_bill.status_code == 200 and my_bill.json()["monthly_price"] == 600000
        inv = client.post(
            "/api/billing/create-invoice",
            json={"months": 1, "provider": "card_transfer", "note": "Test chek"},
            headers=admin_headers,
        )
        assert inv.status_code == 201 and inv.json()["amount"] == 600000
        inv_id = inv.json()["id"]
        assert client.post(f"/api/billing/payments/{inv_id}/approve", headers=super_headers).status_code == 200
        all_p = client.get("/api/billing/payments", headers=super_headers).json()
        assert all_p["total_paid"] >= 600000

        # Click webhook auto-approval test
        import hashlib
        client.put(
            "/api/billing/config",
            json={"card_number": "8600111122223333", "card_holder": "Test", "click_merchant_id": "10", "click_service_id": "20", "click_secret_key": "sec123"},
            headers=super_headers,
        )
        inv2 = client.post("/api/billing/create-invoice", json={"months": 1, "provider": "click"}, headers=admin_headers).json()
        sign = hashlib.md5(f"99920sec123{inv2['invoice_code']}160000012026-12-20".encode()).hexdigest()
        wh = client.post(
            "/api/billing/webhook/click",
            data={
                "click_trans_id": "999",
                "service_id": "20",
                "merchant_trans_id": inv2["invoice_code"],
                "merchant_prepare_id": "1",
                "amount": "600000",
                "action": "1",
                "sign_time": "2026-12-20",
                "sign_string": sign,
            },
        )
        assert wh.status_code == 200 and wh.json()["error"] == 0

        # Tezcheck webhook auto-approval test
        client.put(
            "/api/billing/config",
            json={
                "card_number": "8600111122223333",
                "card_holder": "Test",
                "tezcheck_cash_desk_code": "CD-01",
                "tezcheck_webhook_secret": "tc_sec",
            },
            headers=super_headers,
        )
        inv3 = client.post("/api/billing/create-invoice", json={"months": 1, "provider": "tezcheck"}, headers=admin_headers).json()
        # Wrong secret -> 403; underpaid amount -> 400
        assert client.post(
            "/api/billing/webhook/tezcheck",
            json={"event": "bill.paid", "data": {"order_id": inv3["invoice_code"], "status": "paid"}},
            headers={"X-Webhook-Secret": "wrong_sec"},
        ).status_code == 403
        assert client.post(
            "/api/billing/webhook/tezcheck",
            json={"event": "bill.paid", "data": {"order_id": inv3["invoice_code"], "status": "paid", "amount": 100}},
            headers={"X-Webhook-Secret": "tc_sec"},
        ).status_code == 400
        tc_wh = client.post(
            "/api/billing/webhook/tezcheck",
            json={"event": "bill.paid", "data": {"order_id": inv3["invoice_code"], "status": "paid", "amount": 60000000, "bill_id": "TC-777"}},
            headers={"X-Webhook-Secret": "tc_sec"},
        )
        assert tc_wh.status_code == 200 and tc_wh.json()["status"] == "paid"

        # 16. Expired club -> cashier blocked, admin can log in & pay -> everything unlocks immediately
        c_exp = client.post("/api/clubs", json={"name": "Expired Test", "subscription_days": 1}, headers=super_headers).json()
        c_exp_id = c_exp["id"]
        c_exp_code = c_exp["club_code"]
        assert client.put(f"/api/clubs/{c_exp_id}", json={"set_days": 0}, headers=super_headers).status_code == 200

        # Cashier within 3-day grace period may log in (200) or be blocked (403); admin CAN log in and access billing
        assert client.post("/api/auth/pin-login", json={"club_code": c_exp_code, "pin": "2222"}).status_code in (200, 403)
        exp_adm_headers = get_auth_headers(client, c_exp_code, "admin", "admin123")
        assert client.get("/api/tables", headers=exp_adm_headers).status_code in (200, 403)
        assert client.get("/api/billing/my-status", headers=exp_adm_headers).status_code == 200

        exp_inv = client.post("/api/billing/create-invoice", json={"months": 1, "provider": "tezcheck"}, headers=exp_adm_headers).json()
        assert client.post(
            "/api/billing/webhook/tezcheck",
            json={"event": "bill.paid", "data": {"order_id": exp_inv["invoice_code"], "status": "paid", "amount": exp_inv["amount"] * 100}},
            headers={"X-Webhook-Secret": "tc_sec"},
        ).status_code == 200

        # Immediately after payment: same admin token works on /api/tables AND cashier PIN works!
        assert client.get("/api/tables", headers=exp_adm_headers).status_code == 200
        assert client.post("/api/auth/pin-login", json={"club_code": c_exp_code, "pin": "2222"}).status_code == 200
        assert client.delete(f"/api/clubs/{c_exp_id}", headers=super_headers).status_code == 200

        # 17. SuperAdmin backup download
        bkp = client.get("/api/clubs/backup", headers=super_headers)
        assert bkp.status_code == 200 and len(bkp.content) > 100

        # 18. Debtors CSV export & off-site Backup Sync Key
        csv_res = client.get("/api/debtors/export-csv", headers=admin_headers)
        assert csv_res.status_code == 200 and "text/csv" in csv_res.headers.get("content-type", "")
        bcfg = client.get("/api/clubs/backup-config", headers=super_headers).json()
        sync_key = bcfg["backup_sync_key"]
        assert client.get("/api/clubs/backup-sync", headers={"X-Backup-Key": "bad"}).status_code == 403
        sync_res = client.get("/api/clubs/backup-sync", headers={"X-Backup-Key": sync_key})
        assert sync_res.status_code == 200 and "clubs" in sync_res.json() and "debtors" in sync_res.json()

        # 19. Party / losses tracking (Javlon 1, Jalil 2, Jamshid 3)
        assert client.post(f"/api/tables/{table_id}/start", json={"mode": "open"}, headers=cashier_headers).status_code == 200
        for loser in ("Javlon", "Jalil", "Jamshid", "Jamshid", "Jalil", "Jamshid"):
            assert client.post(f"/api/tables/{table_id}/losses", json={"player": loser}, headers=cashier_headers).status_code == 200
        # Test undo & re-add
        assert client.delete(f"/api/tables/{table_id}/losses/5", headers=cashier_headers).status_code == 200
        assert client.post(f"/api/tables/{table_id}/losses", json={"player": "Jamshid"}, headers=cashier_headers).status_code == 200
        stop_party = client.post(f"/api/tables/{table_id}/stop", json={"payment_method": "cash"}, headers=cashier_headers)
        assert stop_party.status_code == 200 and len(stop_party.json()["losses"]) == 6

        # 20. Cash expenses reduce expected_cash and can be deleted while shift open
        before_exp = client.get("/api/shifts/current", headers=cashier_headers).json()["shift"]["expected_cash"]
        exp_res = client.post("/api/shifts/expenses", json={"amount": 15000, "reason": "Choy va shakar"}, headers=cashier_headers)
        assert exp_res.status_code == 201
        exp_id = exp_res.json()["id"]
        after_exp = client.get("/api/shifts/current", headers=cashier_headers).json()["shift"]
        assert after_exp["expenses_total"] == 15000 and after_exp["expected_cash"] == before_exp - 15000
        assert client.delete(f"/api/shifts/expenses/{exp_id}", headers=cashier_headers).status_code == 200

        # 21. VIP customer CRUD + checkout discount
        vip_res = client.post(
            "/api/vip",
            json={"full_name": "Sardor VIP", "phone": "+998901239988", "discount_percent": 10},
            headers=admin_headers,
        )
        assert vip_res.status_code == 201
        vip_id = vip_res.json()["id"]
        assert any(v["id"] == vip_id for v in client.get("/api/vip", headers=cashier_headers).json())
        assert client.post(f"/api/tables/{table_id}/start", json={"mode": "open"}, headers=cashier_headers).status_code == 200
        vip_stop = client.post(
            f"/api/tables/{table_id}/stop",
            json={"payment_method": "cash", "vip_customer_id": vip_id},
            headers=cashier_headers,
        )
        assert vip_stop.status_code == 200
        vip_after = [v for v in client.get("/api/vip", headers=admin_headers).json() if v["id"] == vip_id][0]
        assert vip_after["visits_count"] == 1
        assert client.delete(f"/api/vip/{vip_id}", headers=admin_headers).status_code == 200

        # 22. Self-service club registration (zero human intervention)
        reg_res = client.post(
            "/api/clubs/register",
            json={
                "club_name": "Auto Self Club",
                "owner_phone": "+998901119900",
                "tables_count": 3,
                "admin_username": "owner",
                "admin_password": "secret123",
                "cashier_pin": "3344",
                "accept_terms": True,
            },
        )
        assert reg_res.status_code == 201
        reg_data = reg_res.json()
        # Duplicate phone (even formatted differently) cannot claim a second 7-day trial
        dup_reg = client.post(
            "/api/clubs/register",
            json={
                "club_name": "Another Free Club",
                "owner_phone": "+998 90 111 99 00",
                "tables_count": 3,
                "admin_username": "owner2",
                "admin_password": "secret123",
                "cashier_pin": "3344",
                "accept_terms": True,
            },
        )
        assert dup_reg.status_code == 400
        assert len(reg_data["club_code"]) == 5 and reg_data["access_token"]
        auto_headers = {"Authorization": f"Bearer {reg_data['access_token']}"}
        assert len(client.get("/api/tables", headers=auto_headers).json()) == 3
        assert client.post("/api/auth/pin-login", json={"club_code": reg_data["club_code"], "pin": "3344"}).status_code == 200
        assert client.delete(f"/api/clubs/{reg_data['user']['club_id']}", headers=super_headers).status_code == 200

        # 23. Public lead saved in DB and manageable by SuperAdmin
        lead_res = client.post(
            "/api/public/lead",
            json={"name": "Alisher", "phone": "+998901234567", "tables_count": 6, "product": "SAMR Biliard"},
        )
        assert lead_res.status_code == 200
        leads = client.get("/api/clubs/leads", headers=super_headers).json()
        assert any(l["name"] == "Alisher" and l["tables_count"] == 6 for l in leads)
        lid = [l["id"] for l in leads if l["name"] == "Alisher"][0]
        assert client.put(f"/api/clubs/leads/{lid}", json={"status": "connected"}, headers=super_headers).status_code == 200
        assert client.delete(f"/api/clubs/leads/{lid}", headers=super_headers).status_code == 200

        # 24. Dynamic Tariff (day/night/weekend split), Table Merge, Anti-Theft Heartbeat & PIR, P&L, Telegram Bot
        from app.services.billing import calculate_table_charge
        from app.models import Tariff
        dyn_t = Tariff(name="Dyn", day_rate=30000, night_rate=45000, weekend_rate=60000, day_start_hour=9, night_start_hour=18, min_minutes=0, round_step_minutes=1)
        # Monday 17:30 -> 18:30 (30m @ 30k + 30m @ 45k = 37,500)
        _, split_amt = calculate_table_charge(datetime(2026, 12, 21, 17, 30), datetime(2026, 12, 21, 18, 30), dyn_t)
        assert split_amt == 37500.0
        # Saturday 14:00 -> 15:00 uses weekend_rate 60,000
        _, wk_amt = calculate_table_charge(datetime(2026, 12, 26, 14, 0), datetime(2026, 12, 26, 15, 0), dyn_t)
        assert wk_amt == 60000.0

        # Table Merge: start tables[0] and tables[1], add bar to tables[0], merge tables[0] -> tables[1]
        t0, t1 = tables[0]["id"], tables[1]["id"]
        assert client.post(f"/api/tables/{t0}/start", json={"mode": "open"}, headers=cashier_headers).status_code == 200
        assert client.post(f"/api/tables/{t1}/start", json={"mode": "open"}, headers=cashier_headers).status_code == 200
        assert client.post(f"/api/tables/{t0}/bar-orders", json={"bar_item_id": bar_items[0]["id"], "quantity": 1}, headers=cashier_headers).status_code == 200
        assert client.post(f"/api/tables/{t0}/merge", json={"target_table_id": t1}, headers=cashier_headers).status_code == 200
        assert client.post(f"/api/tables/{t1}/stop", json={"payment_method": "cash"}, headers=cashier_headers).status_code == 200

        # Anti-theft: force light ON while free -> heartbeat turns OFF + creates alert
        assert client.post(f"/api/relays/{t0}/toggle", json={"turn_on": True}, headers=admin_headers).status_code == 200
        hb = client.post("/api/relays/heartbeat", headers=admin_headers)
        assert hb.status_code == 200 and hb.json()["alerts_triggered"] >= 1

        # PIR dark-play detection
        assert client.put(f"/api/tables/{t0}", json={"pir_sensor_id": "pir_1"}, headers=admin_headers).status_code == 200
        pir = client.post("/api/relays/pir-event", json={"club_code": "10001", "pir_sensor_id": "pir_1", "motion_seconds": 135})
        assert pir.status_code == 200 and pir.json()["alert"] is True

        # P&L Net Profit & Suspicious Audit
        an = client.get("/api/shifts/analytics", headers=admin_headers).json()
        assert "net_profit" in an["today"] and "bar_cogs" in an["month"]
        aud = client.get("/api/shifts/audit-suspicious", headers=admin_headers).json()
        assert len(aud["alerts"]) >= 2

        # Telegram Bot booking webhook
        tg_res = client.post("/api/public/telegram-webhook/10001", json={"message": {"chat": {"id": 999}, "text": "bron 1 Sardor +998901234567"}})
        assert tg_res.status_code == 200 and "band qilindi" in tg_res.json()["reply"]
