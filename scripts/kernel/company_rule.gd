class_name CompanyRule
extends WordedRow
## A company of soldiers the crown can hire: a row of data/army/companies.csv (Companies).

var company := ""
var label := ""
var arm := ""
var men := 0
var home_realm := ""        ## the realm slot whose provinces its men come from
var gold := 0               ## paid down
var days := 0               ## from the payment to its arrival
var pay_permille := 1000    ## its men's pay, of a common soldier's in the field
var training := 0
var morale := 0


static func of(line: CsvLine) -> CompanyRule:
	var out := CompanyRule.new()
	out.company = line.text("company")
	out.label = line.text("label")
	out.arm = line.text("arm")
	out.men = line.whole("men")
	out.home_realm = line.text("home_realm")
	out.gold = line.whole("gold")
	out.days = line.whole("days")
	out.pay_permille = line.whole("pay_permille")
	out.training = line.whole("training")
	out.morale = line.whole("morale")
	if out.men <= 0 or out.gold <= 0 or out.days <= 0:
		line.wrong("men", "a company has men, a price and a day it comes")
	return out


func named() -> Variant:
	return said("label", label)
