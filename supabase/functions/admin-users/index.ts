// إنشاء المستخدمين: للمدراء المصرَّح لهم فقط، وبرمز PIN، وإنشاء المدراء للمدير الأساسي وحده.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const auth = req.headers.get("Authorization") ?? "";
    const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: auth } },
    });
    const { data: allowed } = await caller.rpc("admin_allows", { p_action: "users" });
    if (allowed !== true) return json({ error: "ليس لديك صلاحية إدارة المستخدمين" }, 403);
    const { data: isPrimary } = await caller.rpc("is_primary_admin");
    const { data: me } = await caller.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
    if (!me?.user) return json({ error: "جلسة غير صالحة" }, 401);

    const b = await req.json();
    const email = String(b.email ?? "").trim().toLowerCase();
    const password = String(b.password ?? "");
    const fullName = String(b.full_name ?? "").trim();
    if (!email.includes("@") || password.length < 8 || !fullName) {
      return json({ error: "البيانات غير مكتملة أو كلمة المرور قصيرة" }, 400);
    }
    if (!["merchant", "driver", "admin"].includes(b.role)) {
      return json({ error: "الدور غير صالح" }, 400);
    }
    if (b.role === "admin" && isPrimary !== true) {
      return json({ error: "فقط المدير الأساسي ينشئ حسابات الإدارة" }, 403);
    }
    const rate = Number(b.driver_commission_rate ?? 0);
    if (!(rate >= 0 && rate <= 100)) {
      return json({ error: "نسبة العمولة غير صالحة" }, 400);
    }

    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const { data: pinError } = await admin.rpc("_check_pin", {
      p_user: me.user.id,
      p_pin: String(b.pin ?? ""),
    });
    if (pinError) return json({ error: pinError }, 400);

    const { data, error } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
    });
    if (error || !data.user) {
      const used = (error?.message ?? "").toLowerCase().includes("already");
      return json({ error: used ? "البريد مستخدم مسبقاً" : "تعذر إنشاء الحساب" }, 400);
    }
    const permissions =
      b.role === "admin" && b.permissions && typeof b.permissions === "object"
        ? b.permissions
        : {};
    const { error: profileError } = await admin
      .from("profiles")
      .update({
        full_name: fullName,
        phone_call: String(b.phone_call ?? ""),
        phone_whatsapp: String(b.phone_whatsapp ?? ""),
        city: String(b.city ?? ""),
        address: String(b.address ?? ""),
        role: b.role,
        assigned_routes: Array.isArray(b.assigned_routes) ? b.assigned_routes : [],
        driver_commission_rate: rate,
        permissions,
        is_active: true,
      })
      .eq("id", data.user.id);
    if (profileError) {
      await admin.auth.admin.deleteUser(data.user.id);
      return json({ error: "تعذر حفظ بيانات الحساب" }, 500);
    }
    return json({ id: data.user.id });
  } catch (_) {
    return json({ error: "حدث خطأ غير متوقع" }, 500);
  }
});
