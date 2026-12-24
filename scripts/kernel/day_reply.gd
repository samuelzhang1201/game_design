class_name DayReply
extends Progress
## A day as the kernel tells it (the command `advance_day`). Only a complete one carries its news;
## `ended` is the day it was asked for.

## The day was its month's last, and the month is settled.
var ticked := false
## The day that ended, counted from the reign's first.
var ended := 0
## Where the day began: {tick, day, missive_id, works}.
var day_start := {}
## The last letter there was before it.
var missives_from := 0
## Works finished: {cell, building}.
var finished: Array = []
var arrived: Array = []
var couriers: Array = []
var supply: Array = []
var raids: Array = []
## Attack orders that came to their end, as they are said.
var attacks_ended: Array = []
## Buildings that went idle with the month: {cell, building, missing}.
var idled: Array = []
var hazards: Array = []
