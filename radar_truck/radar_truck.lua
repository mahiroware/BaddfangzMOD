--@name Renault TRM Radar Truck
--@author
--@shared

--[[
    Renault TRM - Camion Radar  (port a Starfall)

    El modelo se baja por HTTP (meshes binarios + texturas) y se dibuja con holograms de mesh.
    Subi la carpeta radar_truck/ a tu repo de GitHub y cambia BASE_URL.

    ENTRADAS (wire):
      Engine  (number)    1 = motor encendido
      Seat    (entity)    asiento opcional: si hay conductor sentado, el motor se enciende solo
      Radar   (wirelink)  ACF Radar (opcional): se oculta y se le manda Active = motor encendido
    Tambien: tocar la tecla USE (E) sobre el chip alterna el motor (solo el owner).

    SALIDAS:
      EngineOn (number)

    El radar solo gira con el motor encendido (y ya arrancado). Al apagarlo frena de a poco.
]]

-- =====================================================================
--  CONFIG
-- =====================================================================
local BASE_URL = "https://raw.githubusercontent.com/TU_USUARIO/TU_REPO/main/radar_truck/"

local MODEL_OFFSET       = Vector(0, 0, 0)   -- posicion del modelo respecto del chip (espacio local del chip)
local MODEL_ANGLE_OFFSET = Angle(0, 0, 0)    -- el frente del camion es +X del chip
local USE_NORMALMAPS     = false             -- true = usa los normal maps (necesita mesh.generateTangents)

-- Radar
local ROTOR_RPM      = 6        -- vueltas por minuto a velocidad crucero
local ROTOR_ACCEL    = 10       -- grados/s^2 al arrancar
local ROTOR_DECEL    = 6        -- grados/s^2 al frenar (inercia)
local ROTOR_NEEDS_RPM = 0.75    -- el motor tiene que estar al 75% de arranque para que empiece a girar

-- Motor
local ENGINE_START_TIME = 2.0   -- segundos hasta ralenti
local ENGINE_STOP_TIME  = 2.5

-- Sonidos (se usa el primer archivo de cada lista que exista en tu juego)
local SOUNDS = {
    engine = { "vehicles/crane/crane_idle_loop3.wav", "vehicles/v8/v8_idle_loop1.wav" },
    gears  = { "vehicles/crane/crane_extend_loop1.wav", "plats/elevator_move_loop1.wav", "ambient/machines/lab_loop1.wav" },
    start  = { "vehicles/crane/crane_startengine1.wav", "vehicles/v8/vehicle_ignition.wav" },
    stop   = { "vehicles/v8/v8_stop1.wav", "vehicles/crane/crane_stopengine1.wav" },
}
local ENGINE_VOLUME = 0.30
local GEARS_VOLUME  = 0.18

-- Humo del escape
local SMOKE_RATE_IDLE = 5       -- particulas/seg por escape en ralenti
local SMOKE_RATE_LOAD = 14      -- ... en movimiento

-- ACF Radar
local HIDE_RADAR_ENTITY = true
local RADAR_ACTIVE_PORT = "Active"   -- nombre del input del radar que lo prende/apaga (nil = no tocar)

-- =====================================================================
--  DATOS DEL MODELO (generado)
-- =====================================================================
-- ==== generado por tools/build_assets.py (no editar a mano) ====
local MODEL_SCALE = 0.5
local MESHES = {
	{ name = "body_LIGHTS", part = "body", mat = "LIGHTS", mins = Vector(-240.12, -74.06, 40.22), maxs = Vector(230.52, 74.65, 193.01) },
	{ name = "body_B", part = "body", mat = "B", mins = Vector(-244.90, -82.75, 1.97), maxs = Vector(187.76, 83.18, 195.30) },
	{ name = "body_A", part = "body", mat = "A", mins = Vector(-244.69, -91.20, 9.68), maxs = Vector(244.90, 91.20, 191.89) },
	{ name = "body_CON", part = "body", mat = "CON", mins = Vector(-27.27, 57.89, 62.95), maxs = Vector(9.39, 75.40, 75.78) },
	{ name = "body_LED", part = "body", mat = "LED", mins = Vector(7.08, 69.00, 68.51), maxs = Vector(7.85, 69.74, 69.10) },
	{ name = "body_WIN", part = "body", mat = "WIN", mins = Vector(175.15, -69.73, 124.33), maxs = Vector(225.29, 70.39, 154.23) },
	{ name = "rotor_LIGHTS", part = "rotor", mat = "LIGHTS", mins = Vector(-147.73, -114.84, 207.16), maxs = Vector(47.90, 182.79, 415.60) },
	{ name = "rotor_B", part = "rotor", mat = "B", mins = Vector(-183.73, -114.84, 74.36), maxs = Vector(86.73, 182.79, 427.59) },
	{ name = "rotor_DISH", part = "rotor", mat = "DISH", mins = Vector(-146.20, -112.35, 253.58), maxs = Vector(-12.24, 180.58, 426.57) },
	{ name = "wheel_1", part = "wheel", mat = "WHEEL", mins = Vector(-32.17, -12.29, -32.08), maxs = Vector(32.17, 12.29, 32.08) },
	{ name = "wheel_2", part = "wheel", mat = "WHEEL", mins = Vector(-32.17, -12.29, -32.09), maxs = Vector(32.17, 12.29, 32.09) },
	{ name = "wheel_3", part = "wheel", mat = "WHEEL", mins = Vector(-32.17, -12.29, -32.09), maxs = Vector(32.17, 12.29, 32.09) },
	{ name = "wheel_4", part = "wheel", mat = "WHEEL", mins = Vector(-32.17, -12.29, -32.09), maxs = Vector(32.17, 12.29, 32.09) },
	{ name = "wheel_5", part = "wheel", mat = "WHEEL", mins = Vector(-32.17, -12.29, -32.09), maxs = Vector(32.17, 12.29, 32.09) },
	{ name = "wheel_6", part = "wheel", mat = "WHEEL", mins = Vector(-32.17, -12.29, -32.09), maxs = Vector(32.17, 12.29, 32.09) },
}
local ROTOR_PIVOT = Vector(-87.68, -0.88, 0.00)
local WHEELS = {
	{ mesh = "wheel_1", pos = Vector(151.62, -61.22, 32.21), radius = 32.08 },
	{ mesh = "wheel_2", pos = Vector(151.52, 61.62, 32.29), radius = 32.09 },
	{ mesh = "wheel_3", pos = Vector(-88.90, -61.42, 32.66), radius = 32.09 },
	{ mesh = "wheel_4", pos = Vector(-89.00, 61.42, 32.75), radius = 32.09 },
	{ mesh = "wheel_5", pos = Vector(-156.91, -61.47, 32.79), radius = 32.09 },
	{ mesh = "wheel_6", pos = Vector(-157.01, 61.37, 32.88), radius = 32.09 },
}
local EXHAUST_TIPS = { Vector(100.67, -68.93, 193.85), Vector(100.57, 69.57, 193.95) }
local MATERIALS = {
	WIN = { diffuse = "win_diffuse.jpg", normal = "win_normal.jpg" },
	A = { diffuse = "a_diffuse.jpg", normal = "a_normal.jpg" },
	B = { diffuse = "b_diffuse.jpg", normal = "b_normal.jpg" },
	WHEEL = { diffuse = "wheel_diffuse.jpg" },
	CON = { diffuse = "con_diffuse.jpg" },
	LIGHTS = { diffuse = "lights_diffuse.jpg" },
	LED = { diffuse = "led_diffuse.png" },
	DISH = { diffuse = "dish_diffuse.png", alphatest = true },
}

-- =====================================================================
--  SERVIDOR: logica de encendido + wire + ACF radar
-- =====================================================================
if SERVER then
    wire.adjustPorts(
        { Engine = "number", Seat = "entity", Radar = "wirelink" },
        { EngineOn = "number" }
    )

    local engineOn = false
    local useToggle = false
    local radarEnt = nil

    local function sendState(ply)
        net.start("trk_state")
        net.writeUInt(engineOn and 1 or 0, 2)
        net.send(ply)
    end

    local function evaluate()
        local on = useToggle

        local e = wire.ports.Engine
        if e and e > 0 then on = true end

        local seat = wire.ports.Seat
        if isValid(seat) then
            local ok, drv = pcall(function() return seat:getDriver() end)
            if ok and isValid(drv) then on = true end
        end

        if on ~= engineOn then
            engineOn = on
            wire.ports.EngineOn = on and 1 or 0
            sendState(nil)
        end

        -- ACF radar (opcional)
        local wl = wire.ports.Radar
        if wl and wl:isValid() then
            local ent = wl:entity()
            if isValid(ent) and ent ~= radarEnt then
                radarEnt = ent
                if HIDE_RADAR_ENTITY then
                    pcall(function() ent:setNoDraw(true) end)
                    pcall(function()
                        ent:setColor(Color(255, 255, 255, 0))
                        ent:setRenderMode(RENDERMODE.TRANSALPHA)
                    end)
                end
            end
            if RADAR_ACTIVE_PORT then
                pcall(function() wl[RADAR_ACTIVE_PORT] = engineOn and 1 or 0 end)
            end
        end
    end

    hook.add("input", "trk_input", evaluate)
    timer.create("trk_eval", 0.25, 0, evaluate)

    hook.add("PlayerUse", "trk_use", function(ply, ent)
        if ent == chip() and ply == owner() then
            useToggle = not useToggle
            evaluate()
        end
    end)

    net.receive("trk_req", function(_, ply)
        sendState(ply)
    end)

    evaluate()
    return
end

-- =====================================================================
--  CLIENTE: descarga, meshes, holograms, animacion, sonido, humo
-- =====================================================================
local byte = string.byte
local WHITE = Color(255, 255, 255, 255)

local function approach(cur, tgt, step)
    if cur < tgt then return math.min(cur + step, tgt) end
    return math.max(cur - step, tgt)
end

local function rnd(a, b) return a + (b - a) * math.random() end

local function pickSound(list)
    for _, path in ipairs(list) do
        local ok, exists = pcall(file.existsInGame, "sound/" .. path)
        if not ok or exists then return path end
    end
    return list[1]
end

-- ---------------------------------------------------------------- materiales
local mats = {}
for key, def in pairs(MATERIALS) do
    local m = material.create("VertexLitGeneric")
    m:setInt("$nocull", 1)          -- robusto frente al orden de los triangulos
    m:setInt("$halflambert", 1)
    if def.alphatest then
        m:setInt("$alphatest", 1)
        m:setFloat("$alphatestreference", 0.4)
    end
    m:setTextureURL("$basetexture", BASE_URL .. "tex/" .. def.diffuse)
    if USE_NORMALMAPS and def.normal then
        m:setTextureURL("$bumpmap", BASE_URL .. "tex/" .. def.normal)
    end
    mats[key] = m
end

-- ---------------------------------------------------------------- decodificacion de meshes
local function decodeMesh(s)
    if s:sub(1, 4) ~= "TRK1" then error("header invalido") end
    local a, b, c, d = byte(s, 5, 8)
    local nv = a + b * 256 + c * 65536 + d * 16777216
    a, b, c, d = byte(s, 9, 12)
    local ni = a + b * 256 + c * 65536 + d * 16777216

    local verts = {}
    local p = 13
    for i = 1, nv do
        local x1, x2, y1, y2, z1, z2, u1, u2, v1, v2, n1, n2, n3 = byte(s, p, p + 12)
        local x = x1 + x2 * 256; if x >= 32768 then x = x - 65536 end
        local y = y1 + y2 * 256; if y >= 32768 then y = y - 65536 end
        local z = z1 + z2 * 256; if z >= 32768 then z = z - 65536 end
        if n1 >= 128 then n1 = n1 - 256 end
        if n2 >= 128 then n2 = n2 - 256 end
        if n3 >= 128 then n3 = n3 - 256 end
        verts[i] = {
            pos = Vector(x / 20, y / 20, z / 20),
            normal = Vector(n1 / 127, n2 / 127, n3 / 127),
            u = (u1 + u2 * 256) / 65535,
            v = (v1 + v2 * 256) / 65535,
            color = WHITE,
        }
        p = p + 13
        if i % 400 == 0 and quotaAverage() > quotaMax() * 0.5 then coroutine.yield() end
    end

    local tris = {}
    for t = 1, ni do
        local lo, hi = byte(s, p, p + 1)
        tris[t] = verts[lo + hi * 256 + 1]
        p = p + 2
        if t % 800 == 0 and quotaAverage() > quotaMax() * 0.5 then coroutine.yield() end
    end
    return tris
end

-- ---------------------------------------------------------------- estado de animacion
local holos = { body = {}, rotor = {}, wheels = {} }
local engineOn = false
local rpm = 0                 -- 0..1 (arranque del motor)
local rotorSpeed = 0          -- grados/s
local rotorYaw = 0
local wheelPitch = 0
local ready = false

local function newHolo(m, msh)
    local h = hologram.create(chip():getPos(), chip():getAngles(), "models/holograms/cube.mdl")
    if not h then return nil end
    h:setMesh(msh)
    h:setMeshMaterial(mats[m.mat])
    pcall(function() h:setRenderBounds(m.mins - Vector(8, 8, 8), m.maxs + Vector(8, 8, 8)) end)
    return h
end

local meshInfo = {}
for _, m in ipairs(MESHES) do meshInfo[m.name] = m end

local wheelByMesh = {}
for _, w in ipairs(WHEELS) do wheelByMesh[w.mesh] = w end

-- ---------------------------------------------------------------- carga secuencial
local pending = {}
for _, m in ipairs(MESHES) do pending[#pending + 1] = m.name end
local downloaded = {}

local function buildAll()
    local co = coroutine.wrap(function()
        for _, m in ipairs(MESHES) do
            local tris = decodeMesh(downloaded[m.name])
            if USE_NORMALMAPS and mesh.generateTangents then pcall(mesh.generateTangents, tris) end
            coroutine.yield()
            local msh = mesh.createFromTable(tris)
            local h = newHolo(m, msh)
            if h then
                if m.part == "body" then
                    holos.body[#holos.body + 1] = h
                elseif m.part == "rotor" then
                    holos.rotor[#holos.rotor + 1] = h
                else
                    local w = wheelByMesh[m.name]
                    holos.wheels[#holos.wheels + 1] = { holo = h, pos = w.pos, radius = w.radius }
                end
            else
                print("[Radar Truck] sin cuota de holograms para " .. m.name)
            end
            coroutine.yield()
        end
        return true
    end)

    hook.add("think", "trk_build", function()
        while quotaAverage() < quotaMax() * 0.6 do
            local ok, done = pcall(co)
            if not ok then
                print("[Radar Truck] error construyendo meshes: " .. tostring(done))
                hook.remove("think", "trk_build")
                return
            end
            if done then
                hook.remove("think", "trk_build")
                ready = true
                print("[Radar Truck] modelo cargado")
                net.start("trk_req")
                net.send()
                return
            end
        end
    end)
end

local function fetchNext()
    local name = table.remove(pending, 1)
    if not name then return buildAll() end
    local function try()
        if not http.canRequest() then
            timer.simple(0.25, try)
            return
        end
        http.get(BASE_URL .. "mesh/" .. name .. ".bin", function(body, len, headers, code)
            if code ~= 200 or not body or #body < 12 then
                print("[Radar Truck] fallo descargando " .. name .. " (HTTP " .. tostring(code) .. "). Revisa BASE_URL.")
                return
            end
            downloaded[name] = body
            fetchNext()
        end, function(err)
            print("[Radar Truck] error HTTP en " .. name .. ": " .. tostring(err))
        end)
    end
    try()
end

fetchNext()

net.receive("trk_state", function()
    engineOn = net.readUInt(2) == 1
end)

-- ---------------------------------------------------------------- sonido
local snd = {}
local function mkSound(key)
    if snd[key] ~= nil then return snd[key] end
    local ok, s = pcall(sound.create, chip(), pickSound(SOUNDS[key]))
    snd[key] = ok and s or false
    return snd[key]
end

local function playOnce(key)
    local s = mkSound(key)
    if s then pcall(function() s:stop(); s:play(); s:setVolume(0.5) end) end
end

local engineSndPlaying, gearsSndPlaying = false, false
local nextSound = 0

local function updateSounds(now, load)
    if now < nextSound then return end
    nextSound = now + 0.1

    local e = rpm > 0.02 and mkSound("engine")
    if e then
        if not engineSndPlaying then pcall(function() e:play() end); engineSndPlaying = true end
        pcall(function()
            e:setVolume(ENGINE_VOLUME * math.min(1, rpm * 1.4 + 0.1), 0.1)
            e:setPitch(50 + 55 * rpm + 35 * load, 0.1)
        end)
    elseif engineSndPlaying and snd.engine then
        pcall(function() snd.engine:stop() end)
        engineSndPlaying = false
    end

    local g = rotorSpeed > 0.5 and mkSound("gears")
    if g then
        local f = math.min(1, rotorSpeed / (ROTOR_RPM * 6))
        if not gearsSndPlaying then pcall(function() g:play() end); gearsSndPlaying = true end
        pcall(function()
            g:setVolume(GEARS_VOLUME * f, 0.2)
            g:setPitch(55 + 45 * f, 0.2)
        end)
    elseif gearsSndPlaying and snd.gears then
        pcall(function() snd.gears:stop() end)
        gearsSndPlaying = false
    end
end

-- ---------------------------------------------------------------- humo
local emitter = nil
local smokeMats = {}
local smokeAcc = 0

local function initSmoke()
    local ok, em = pcall(particle.create, chip():getPos(), false)
    if not ok or not em then return end
    emitter = em
    for i = 1, 9 do
        local ok2, mt = pcall(material.load, "particle/smokesprites_000" .. i)
        if ok2 and mt then smokeMats[#smokeMats + 1] = mt end
    end
    if #smokeMats == 0 then emitter = nil end
end
initSmoke()

local function emitSmoke(dt, rootPos, rootAng, vel, load)
    if not emitter or rpm < 0.12 then return end
    smokeAcc = smokeAcc + (SMOKE_RATE_IDLE + (SMOKE_RATE_LOAD - SMOKE_RATE_IDLE) * load) * rpm * dt
    while smokeAcc >= 1 do
        smokeAcc = smokeAcc - 1
        for _, tip in ipairs(EXHAUST_TIPS) do
            local wp = localToWorld(tip, Angle(0, 0, 0), rootPos, rootAng)
            local ok, p = pcall(function()
                return emitter:add(smokeMats[math.random(#smokeMats)], wp, 2, 8 + 8 * load, 0, 0,
                    60 + 50 * load, 0, 1.5 + 0.8 * load)
            end)
            if ok and p then
                local up = rootAng:getUp() * (26 + 22 * load)
                local back = rootAng:getForward() * -(4 + 10 * load)
                p:setVelocity(vel * 0.5 + up + back + Vector(rnd(-4, 4), rnd(-4, 4), rnd(-2, 2)))
                p:setGravity(Vector(0, 0, 14))
                p:setAirResistance(55)
                p:setRoll(rnd(0, 360))
                p:setRollDelta(rnd(-1.2, 1.2))
                local g = math.floor(rnd(95, 150) - 45 * load)
                p:setColor(Color(g, g, g))
            end
        end
    end
end

-- ---------------------------------------------------------------- loop principal
local last = timer.realtime()
local prevEngineOn = false

hook.add("think", "trk_anim", function()
    if not ready then return end
    local ent = chip()
    if not isValid(ent) then return end

    local now = timer.realtime()
    local dt = math.min(now - last, 0.1)
    last = now

    -- motor
    if engineOn ~= prevEngineOn then
        playOnce(engineOn and "start" or "stop")
        prevEngineOn = engineOn
    end
    rpm = approach(rpm, engineOn and 1 or 0, dt / (engineOn and ENGINE_START_TIME or ENGINE_STOP_TIME))

    -- radar: solo gira con el motor arrancado
    local rotorTarget = (engineOn and rpm >= ROTOR_NEEDS_RPM) and (ROTOR_RPM * 6) or 0
    rotorSpeed = approach(rotorSpeed, rotorTarget, (rotorTarget > rotorSpeed and ROTOR_ACCEL or ROTOR_DECEL) * dt)
    rotorYaw = (rotorYaw + rotorSpeed * dt) % 360

    -- velocidad (se usa el padre si el chip esta soldado/parentado a otro prop)
    local base = ent
    for _ = 1, 4 do
        local par = base:getParent()
        if not isValid(par) then break end
        base = par
    end
    local vel = base:getVelocity()
    local rootPos, rootAng = localToWorld(MODEL_OFFSET, MODEL_ANGLE_OFFSET, ent:getPos(), ent:getAngles())
    local fwdSpeed = vel:dot(rootAng:getForward())
    local load = math.min(1, math.abs(fwdSpeed) / 350)

    -- carroceria
    for _, h in ipairs(holos.body) do
        if isValid(h) then h:setPos(rootPos); h:setAngles(rootAng) end
    end

    -- conjunto del radar (gira sobre su eje vertical)
    local rp, ra = localToWorld(ROTOR_PIVOT, Angle(0, rotorYaw, 0), rootPos, rootAng)
    for _, h in ipairs(holos.rotor) do
        if isValid(h) then h:setPos(rp); h:setAngles(ra) end
    end

    -- ruedas
    local r = holos.wheels[1] and holos.wheels[1].radius or 32
    wheelPitch = (wheelPitch + (fwdSpeed * dt / r) * (180 / math.pi)) % 360
    for _, w in ipairs(holos.wheels) do
        if isValid(w.holo) then
            local wp, wa = localToWorld(w.pos, Angle(wheelPitch, 0, 0), rootPos, rootAng)
            w.holo:setPos(wp)
            w.holo:setAngles(wa)
        end
    end

    updateSounds(now, load)
    emitSmoke(dt, rootPos, rootAng, vel, load)
end)
