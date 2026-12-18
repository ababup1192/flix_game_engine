pub mod Plugin.UtilityAi {
    use fge::{Sort}
    pub enum Mode { case Best case TopK(Int32) case Weighted case Softmax(Float64) }
    pub type alias Factor[a] = {label=String, weight=Float64, evaluate=a -> Float64}

    pub def factor(label:String, weight:Float64, evaluate:a -> Float64):Factor[a] =
        {label=label, weight=weight, evaluate=evaluate}

    def clamp(x:Float64):Float64 = if(x>1.0) 1.0 else if(x>0.0) x else 0.0
    pub def linear(low:Float64, high:Float64, x:Float64):Float64 =
        if(high==low) 0.0 else clamp((x-low)/(high-low))
    pub def inverse(x:Float64):Float64 = 1.0-clamp(x)
    pub def threshold(edge:Float64,x:Float64):Float64 = if(x>=edge) 1.0 else 0.0
    pub def quadratic(x:Float64):Float64 = clamp(x)*clamp(x)
    pub def sigmoid(center:Float64, slope:Float64, x:Float64):Float64 =
        1.0/(1.0+Float64.exp((center-x)*slope))

    def term(f:Factor[a], x:a):Float64 = f#weight*clamp((f#evaluate)(x))
    pub def explain(fs:List[Factor[a]], x:a):List[(String,Float64)] =
        List.map(f -> (f#label,term(f,x)),fs)
    pub def score(fs:List[Factor[a]], x:a):Float64 =
        List.foldLeft((v,f) -> v+term(f,x),0.0,fs)

    def best(xs:List[(a,Float64)]):Option[(a,Float64)] = match xs {
        case Nil => None
        case h :: t => Some(List.foldLeft((u,v) -> if(snd(v)>snd(u)) v else u,h,t))
    }
    def draw(r:Float64, xs:List[(a,Float64)]):Option[a] = match xs {
        case Nil => None
        case (x,w) :: t => if(r<w or List.isEmpty(t)) Some(x) else draw(r-w,t)
    }
    // 抽選値は呼び出し側から渡す。戦闘の乱数列を進めない。
    pub def pick(mode:Mode, roll:Float64, xs:List[(a,Float64)]):Option[a] =
        match best(xs) {
            case None => None
            case Some((winner,top)) =>
                let weights=match mode {
                    case Mode.Best => Nil
                    case Mode.TopK(k) => List.map(q -> (fst(q),1.0),
                        List.take(k,Sort.sortStableBy(q -> -snd(q),xs)))
                    case Mode.Weighted => List.filter(q -> snd(q)>0.0,xs)
                    case Mode.Softmax(t) => if(t<=0.0) Nil else List.map(q -> (fst(q),Float64.exp((snd(q)-top)/t)),xs)
                };
                let total=List.foldLeft((v,q) -> v+snd(q),0.0,weights);
                if(total<=0.0) Some(winner) else draw(clamp(roll)*total,weights)
        }
    pub def chooseFrom(mode:Mode, roll:Float64, fs:List[Factor[a]], xs:List[a]):Option[a] =
        pick(mode,roll,List.map(x -> (x,score(fs,x)),xs))
}
