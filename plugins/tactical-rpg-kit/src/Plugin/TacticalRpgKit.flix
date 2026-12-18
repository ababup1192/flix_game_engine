pub mod Plugin.TacticalRpgKit {
    pub type alias Forecast = {
        damage=Int32, accuracy=Int32, lethal=Bool, onHit=Int32, onMiss=Int32
    }

    pub def damage(power:Int32, guard:Int32, minimum:Int32, maximum:Int32):Int32 =
        let d=power-guard;
        if(d<minimum) minimum else if(d>maximum) maximum else d

    pub def trueHit(rate:Int32):Int32 =
        let p=if(rate<0) 0 else if(rate>100) 100 else rate;
        100*p+(if(p>50) (p-50)*(100-p) else 0)

    pub def randomStep(n:Int32):Int32 =
        let q=n/127773;
        let x=16807*(n-q*127773)-2836*q;
        if(x>0) x else x+2147483647

    pub def connects(rate:Int32, sample:Int32):Bool =
        sample<trueHit(rate)

    pub def counterDamage(hp:Int32, targetHp:Int32, distance:Int32, reach:Int32, compute:Unit -> Int32, shield:Int32):Int32 =
        if(hp<=0 or targetHp<=0 or distance>reach) 0
        else {
            let amount=compute();
            if(shield>0 and amount>shield) shield else amount
        }

    pub def forecast(hp:Int32, amount:Int32, rate:Int32, counter:Int32):Forecast =
        let lethal=amount>=hp;
        {damage=amount,accuracy=rate,lethal=lethal,onHit=if(lethal) 0 else counter,onMiss=if(rate>=100) 0 else counter}

    pub def preview(rules:Plugin.TurnGauge.Rules[a], count:Int32, units:List[a], attack:a -> Forecast):List[Forecast] =
        List.map(attack,Plugin.TurnGauge.preview(rules,count,units))
}
