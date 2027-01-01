extends Node2D

# Hand-lettered at the same resolution as the valley.
const LETTERS = [
	["1111110","1100011","1100011","1111110","1101100","1100110","1100011"],
	["11111","01110","01110","01110","01110","01110","11111"],
	["1100011","1100110","1101100","1111000","1101100","1100110","1100011"],
	["0111110","1100011","1100011","1100011","1100011","1100011","0111110"],
	["01110","11011","11011","11111","11011","11011","11011"],
	["111","010","010","010","010","010","111"]
]

func rect(x,y,w,h,c):
	draw_rect(Rect2(x,y,w,h),Color(c))

func _draw():
	for x in [19,107]:
		rect(x,-45,3,49,"472a32")
		rect(x+1,-45,1,49,"da9852")
		for j in range(-38,3,5): rect(x,j,3,1,"815046")
	rect(2,6,128,39,"512734")
	rect(0,9,132,33,"512734")
	rect(2,5,128,36,"924437")
	for i in 3:
		rect(2,4+12*i,128,12,"683139")
		rect(3,3+12*i,126,11,"ba6036")
		rect(4,3+12*i,124,2,"ffbf60")
		rect(3,5+12*i,126,2,"e58337")
		rect(3,12+12*i,126,2,"9c4530")
		for x in range(6,126,13):
			rect(x,8+i*12+(x%4),7,1,"c97139")
	for x in [5,124]:
		for y in [6,33]:
			rect(x,y,3,3,"70323c")
			rect(x,y,2,2,"ffde88")
	for border in [true,false]:
		var x = 10
		for i in LETTERS.size():
			var step = 3 if i<4 else 2
			var y = 11 if i<4 else 18
			if i==4: x+=2
			for row in 7:
				for col in LETTERS[i][row].length():
					if LETTERS[i][row][col]=="0": continue
					var a = x+col*step
					var b = y+row*step
					if border:
						rect(a-1,b-2,step+2,step+5,"512233")
						rect(a-2,b-1,step+4,step+3,"512233")
					else:
						rect(a,b,step,step,"ffec9a" if row<5 else "ffbc52")
						if not row: rect(a,b,step,1,"fffde1")
			x+=LETTERS[i][0].length()*step+4
	for x in [4,117]:
		for i in range(11):
			rect(x+i,4-i/2,2,1,"3d5536")
			rect(x+i,3-i/2,2,1,"86ae40")
		for pt in [[0,2],[4,0],[9,-1]]:
			rect(x+pt[0],pt[1],4,3,"336441")
			rect(x+pt[0]+1,pt[1]-1,3,2,"bad64d")
	for x in [1,124]:
		rect(x,3,3,3,"a33732")
		rect(x,3,2,1,"ff9060")

