// دالة إنشاء المستخدمين: تعمل بمفتاح service_role على الخادم فقط، وتقبل المديرين وحدهم.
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
    const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    });
    const { data: role } = await caller.rpc("my_role");
    if (role !== "admin") return json({ error: "للإدارة فقط" }, 403);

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
    const rate = Number(b.driver_commission_rate ?? 0);
    if (!(rate >= 0 && rate <= 100)) {
      return json({ error: "نسبة العمولة غير صالحة" }, 400);
    }

    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const { data, error } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
    });
    if (error || !data.user) {
      const used = (error?.message ?? "").toLowerCase().includes("already");
      return json({ error: used ? "البريد مستخدم مسبقاً" : "تعذر إنشاء الحساب" }, 400);
    }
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
