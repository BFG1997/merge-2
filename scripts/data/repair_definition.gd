class_name RepairDefinition
extends Resource
## Определение ремонта комнаты. Данные ремонтов живут в res://data/repairs/.
##
## Ремонты выполняются строго последовательно (по order_number), каждый
## стоит star_cost звёзд и требует выполненного сюжетного заказа
## required_order_id. Все десять ремонтов ссылаются на существующие
## сюжетные заказы story_01..story_30 (этап 4): полный путь до десятого
## ремонта проходится штатно.
##
## show_layers/hide_layers задают изменение видимых слоёв комнаты после
## ремонта. Единая геометрия и фиксированный порядок отрисовки слоёв —
## см. RoomLayers.

@export var id: String = ""
## Порядковый номер в последовательности ремонтов (1..10).
@export var order_number: int = 0
## Короткое название для карточки ремонта.
@export var title: String = ""
## Краткое описание работ.
@export var description: String = ""
## Заказ, который должен быть выполнен до ремонта.
@export var required_order_id: String = ""
## Стоимость в звёздах (на этом этапе каждый ремонт стоит ровно 1 звезду).
@export var star_cost: int = 1
## Слои, которые появляются после ремонта.
@export var show_layers: Array[String] = []
## Слои, которые скрываются после ремонта.
@export var hide_layers: Array[String] = []
