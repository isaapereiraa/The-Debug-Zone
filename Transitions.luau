local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local function evt(name)
	if not ReplicatedStorage:FindFirstChild(name) then
		Instance.new("RemoteEvent", ReplicatedStorage).Name = name
	end
	return ReplicatedStorage[name]
end

local NarrativeEvent = evt("NarrativeEvent")
local TransitionEvent = evt("TransitionEvent")

-- -- NARRATIVA POR MUNDO ------------------------------------------------------
local NARRATIVES = {
	[1] = {
		enter = {
			title = "ZONA DE CUARENTENA",
			text = "Refugio 7. La última línea de defensa contra el apocalipsis. Los robots llegan desde el exterior con su código corrompido por BUG-19. Si los admites sin revisar, los bugs se propagan al refugio y todo colapsa. Examina cada script, corrige los errores y salva a los que puedas. Completa la cuota y la puerta al Laboratorio se abrirá.",
			duration = 10,
		},
		exit = {
			title = "REFUGIO SEGURO",
			text = "Has estabilizado la zona de cuarentena. Los robots admitidos están a salvo. Pero el laboratorio interior ha sido comprometido. Sigue la flecha hasta la puerta del refugio y cruza al Laboratorio Infectado. Las terminales te esperan.",
			duration = 8,
		},
		progress = {
			title = "CUARENTENA",
			text = "Robots admitidos: %d/%d. Cada código corregido es una vida salvada. Sigue así.",
			duration = 4,
		},
	},
	[2] = {
		enter = {
			title = "LABORATORIO INFECTADO",
			text = "El sistema central del refugio está comprometido. Las luces parpadean. El aire pesa. Tres terminales contienen código corrupto: una de depuración, una de verdadero/falso y una de cables de flujo. Repáralas antes de que el gas tóxico llene el laboratorio. Si lo logras, el Puente de Datos te llevará al núcleo.",
			duration = 10,
		},
		gas_warning = {
			title = "ALERTA DE GAS",
			text = "El gas tóxico está subiendo. Las paredes filtran vapor ácido. Repara las terminales antes de que el laboratorio quede intransitable.",
			duration = 5,
		},
		complete = {
			title = "LABORATORIO DESPEJADO",
			text = "Los sistemas vuelven a la vida. Las luces se estabilizan. El gas se disipa. Sigue la flecha hasta el Puente de Datos. Al otro lado espera el núcleo del virus.",
			duration = 7,
		},
	},
	[3] = {
		enter = {
			title = "NÚCLEO NEXUS",
			text = "Estás en el corazón de BUG-19. La sala vibra con código corrupto. Tres fragmentos malignos protegen el núcleo: dos con código, uno con cables. Neutralizalos en 180 segundos o el virus se propagará sin remedio. La humanidad depende de ti.",
			duration = 10,
		},
		warning_60 = {
			title = "60 SEGUNDOS",
			text = "El núcleo del virus empieza a expandirse. Las paredes de código se desmoronan. Queda un minuto.",
			duration = 5,
		},
		warning_30 = {
			title = "30 SEGUNDOS",
			text = "El sistema está al borde del colapso. Los fragmentos aun resisten. Neutralizalos ahora o todo se pierde.",
			duration = 5,
		},
		victory = {
			title = "NÚCLEO NEUTRALIZADO",
			text = "Inyectaste la cura en el núcleo. BUG-19 se desintegra línea a línea. Las pantallas recuperan sus colores. Los sistemas del refugio vuelven a estar en línea. Eres el guardián que salvó lo que quedaba de la civilización.",
			duration = 10,
		},
		defeat = {
			title = "SISTEMA COLAPSADO",
			text = "El virus se propagó sin control. Los sistemas del refugio cayeron uno tras otro. Las luces se apagan. Pero aun puedes intentarlo de nuevo. La próxima vez, más rápido.",
			duration = 7,
		},
	},
}

-- -- TELETRANSPORTAR JUGADOR --------------------------------------------------
function TeleportPlayer(player, targetPosition, fadeDuration, toWorld)
	fadeDuration = fadeDuration or 1.5
	
	-- Fade out con info del mundo destino para tematizar
	TransitionEvent:FireClient(player, {
		type = "fade_out",
		duration = fadeDuration * 0.4,
		toWorld = toWorld,
	})
	
	task.wait(fadeDuration * 0.4)
	
	-- Teletransportar
	local char = player.Character
	if char and char:FindFirstChild("HumanoidRootPart") then
		char.HumanoidRootPart.CFrame = CFrame.new(targetPosition) + Vector3.new(0, 3, 0)
	end
	
	-- Fade in
	TransitionEvent:FireClient(player, {
		type = "fade_in",
		duration = fadeDuration * 0.6,
	})
end

-- -- MOSTRAR NARRATIVA --------------------------------------------------------
function ShowNarrative(player, worldId, key, ...)
	local narrative = NARRATIVES[worldId]
	if not narrative then return end
	
	local entry = narrative[key]
	if not entry then return end
	
	local text = entry.text
	if ... then
		text = string.format(text, ...)
	end
	
	NarrativeEvent:FireClient(player, {
		title = entry.title,
		text = text,
		duration = entry.duration,
	})
end

-- -- EXPONER FUNCIONES GLOBALES -----------------------------------------------
_G.Transitions = {
	TeleportPlayer = TeleportPlayer,
	ShowNarrative = ShowNarrative,
}

print("[Transitions] Sistema de transiciones y narrativa cargado")
